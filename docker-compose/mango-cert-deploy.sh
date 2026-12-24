#!/bin/bash
# Install in Certbot's deploy directory. See README.md for the configuration.
set -euo pipefail
umask 077
export LC_ALL=C
mapfile -t settings < /etc/mango-cloud/deployment.conf
[[ ${#settings[@]} == 3 ]] || { echo "Invalid deployment.conf" >&2; exit 1; }
owner=${settings[0]}
project=${settings[1]}
domain=${settings[2]}
[[ $project == /* && -n $owner && $domain =~ ^[a-zA-Z0-9.-]+$ ]] || exit 1
lineage="/etc/letsencrypt/live/$domain"
[[ ${RENEWED_LINEAGE:?Missing certificate lineage} == "$lineage" ]] || exit 0

# Read only the selected lineage as root. Write and run Compose as the deployer.
tar -chf - -C "$lineage" fullchain.pem chain.pem privkey.pem |
  runuser -u "$owner" -- bash -euo pipefail -c '
    umask 077
    cd -- "$1"
    [[ -f docker-compose.yml && -d certs ]] || exit 1
    exec 9<certs
    flock -n 9 || { echo "Another certificate deployment is running" >&2; exit 1; }
    stage=$(mktemp -d certs/.renew.XXXXXXXX)
    trap "rm -rf -- \"\$stage\"" EXIT
    tar -xf - -C "$stage" --no-same-owner
    openssl x509 -in "$stage/fullchain.pem" -noout -checkend 0
    openssl x509 -in "$stage/fullchain.pem" -checkhost "$2" -noout | grep -F "does match certificate"
    openssl x509 -in "$stage/chain.pem" -noout
    openssl x509 -in "$stage/fullchain.pem" -pubkey -noout > "$stage/pub"
    openssl pkey -in "$stage/privkey.pem" -pubout | cmp - "$stage/pub"

    docker compose config -q
    running=$(docker compose ps --services --status running)
    targets=()
    for service in owsec owgw owfms owprov owanalytics owsub owgw-ui owprov-ui; do
      if grep -Fxq "$service" <<< "$running"; then targets+=("$service"); fi
    done
    chmod 600 "$stage/privkey.pem"
    chmod 644 "$stage/fullchain.pem" "$stage/chain.pem"

    # A live TLS handshake verifies key access even in minimal images without a shell.
    declare -A ports=([owsec]=16001 [owgw]="16002 16003" [owfms]=16004
        [owprov]=16005 [owsub]=16006 [owanalytics]=16009 [owgw-ui]=443 [owprov-ui]=8443)

    check_tls() {
        local port peer
        for port in ${ports[$1]}; do
            peer=$(timeout 4 openssl s_client -connect "127.0.0.1:$port" -servername "$domain" \
                </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 2>/dev/null) || return 1
            [[ $peer == "$expected" ]] || return 1
        done
    }

    recreate() {
        local service expected deadline
        expected=$(openssl x509 -in certs/restapi-public-cert.pem -noout -fingerprint -sha256) || return 1
        docker compose up -d --no-deps --force-recreate --pull never "${targets[@]}" || return 1
        deadline=$((SECONDS + 120))
        for service in "${targets[@]}"; do
            until check_tls "$service"; do
                if (( SECONDS >= deadline )); then
                    echo "TLS readiness failed for $service" >&2
                    return 1
                fi
                sleep 2
            done
        done
    }

    domain=$2
    files=(restapi-public-{key,cert,ca}.pem)
    mkdir "$stage/old"
    for file in "${files[@]}"; do
        path=certs/$file
        [[ ! -L $path ]] || exit 1
        if [[ -e $path ]]; then
            [[ -f $path ]] || exit 1
            ln "$path" "$stage/old/$file"
        elif (( ${#targets[@]} )); then
            echo "Missing $path. Stop target services before initial installation." >&2
            exit 1
        fi
    done

    restarted=0
    finish() {
        local status=$? failed=0 file
        trap - EXIT
        trap "" HUP INT TERM
        if (( status != 0 )); then
            echo "Deployment failed. Restoring previous certificate files." >&2
            for file in "${files[@]}"; do
                if [[ -f $stage/old/$file ]]; then
                    [[ $stage/old/$file -ef certs/$file ]] && continue
                    ln "$stage/old/$file" "$stage/$file" &&
                        mv -fT "$stage/$file" "certs/$file" || failed=1
                else
                    rm -f "certs/$file" || failed=1
                fi
            done
            if (( restarted && !failed )); then
                recreate || failed=1
            fi
        fi
        if (( failed )); then
            echo "Recovery incomplete. Protected backup retained in $stage/old" >&2
        else
            rm -rf -- "$stage"
        fi
        exit "$status"
    }
    trap finish EXIT
    trap "exit 1" HUP INT TERM
    mv -fT "$stage/privkey.pem" certs/restapi-public-key.pem
    mv -fT "$stage/fullchain.pem" certs/restapi-public-cert.pem
    mv -fT "$stage/chain.pem" certs/restapi-public-ca.pem
    if (( ${#targets[@]} )); then
        restarted=1
        recreate
    fi
    echo "Installed certificate for $2. Recreated: ${targets[*]:-none}"
  ' mango-cert-deploy "$project" "$domain"
