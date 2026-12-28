#!/bin/bash
# Install in Certbot's deploy directory. See README.md for the configuration.
set -euo pipefail
umask 077
export LC_ALL=C
mapfile -t settings < /etc/mango-cloud/deployment.conf
[[ ${#settings[@]} == 4 ]] || { echo "Invalid deployment.conf. Reinstall the hook and configuration from the README." >&2; exit 1; }
owner=${settings[0]}
project=${settings[1]}
domain=${settings[2]}
compose_project=${settings[3]}
[[ $compose_project =~ ^[a-z0-9][a-z0-9_-]*$ ]] || exit 1
[[ $project == /* && -n $owner && $domain =~ ^[a-zA-Z0-9.-]+$ ]] || exit 1
lineage="/etc/letsencrypt/live/$domain"
[[ ${RENEWED_LINEAGE:?Missing certificate lineage} == "$lineage" ]] || exit 0

# Read only the selected lineage as root. Write and run Compose as the deployer.
tar -chf - -C "$lineage" fullchain.pem chain.pem privkey.pem |
  runuser -u "$owner" -- bash -euo pipefail -c '
    umask 077
    cd -- "$1"
    [[ -f docker-compose.yml && -d certs ]] || exit 1
    export COMPOSE_PROJECT_NAME=$3
    exec 9<certs
    flock -n 9 || { echo "Maintenance or renewal in progress. Retry the renewed lineage after releasing the lock." >&2; exit 1; }
    stage=$(mktemp -d certs/.renew.XXXXXXXX)
    trap "rm -rf -- \"\$stage\"" EXIT
    tar -xf - -C "$stage" --no-same-owner
    # Trust only the host CA store. Extract intermediates from the exact
    # bundle that services will present, never supplement it from chain.pem.
    openssl x509 -in "$stage/fullchain.pem" -out "$stage/leaf.pem"
    sed "1,/-----END CERTIFICATE-----/d" "$stage/fullchain.pem" > "$stage/intermediates.pem"
    chain_args=()
    if grep -q -- "-----BEGIN CERTIFICATE-----" "$stage/intermediates.pem"; then
        chain_args=(-untrusted "$stage/intermediates.pem")
    fi
    openssl verify -purpose sslserver -verify_hostname "$2" "${chain_args[@]}" "$stage/leaf.pem"
    openssl x509 -in "$stage/fullchain.pem" -noout -checkend 0
    openssl x509 -in "$stage/fullchain.pem" -checkhost "$2" -noout | grep -F "does match certificate"
    openssl x509 -in "$stage/chain.pem" -noout
    # Certbot writes fullchain.pem as the leaf followed by chain.pem.
    cmp -s "$stage/intermediates.pem" "$stage/chain.pem" || {
        echo "Certificate chain differs from the fullchain intermediates." >&2
        exit 1
    }
    openssl x509 -in "$stage/fullchain.pem" -pubkey -noout > "$stage/pub"
    openssl pkey -in "$stage/privkey.pem" -pubout | cmp - "$stage/pub"

    docker compose config -q
    running=$(docker compose ps --services --status running)
    targets=()
    for service in owsec owgw owfms owprov owanalytics owsub owgw-ui owprov-ui; do
      if grep -Fxq "$service" <<< "$running"; then targets+=("$service"); fi
    done
    # Use the same Compose reconciliation logic as "up", including env_file
    # values. Fail closed on unsupported or unrecognized dry-run output.
    check_deployment() {
        local plan service id name workdir ref configured active resolved
        plan=$(docker compose --dry-run --progress plain up -d --no-deps --no-build --pull never "${targets[@]}" 2>&1) || return 1
        if grep -Eiq "(^|[[:space:]])(recreate|create|start|stop|remove|restart|kill|pull|build)[a-z]*([[:space:]]|$)" <<< "$plan"; then
            echo "Compose would change the running deployment." >&2
            return 1
        fi
        for service in "${targets[@]}"; do
            id=$(docker compose ps -q "$service") || return 1
            [[ -n $id && $id != *[[:space:]]* ]] || return 1
            workdir=$(docker inspect -f "{{ index .Config.Labels \"com.docker.compose.project.working_dir\" }}" "$id") || return 1
            [[ $workdir == /* && $workdir -ef . ]] || return 1
            name=$(docker inspect -f "{{.Name}}" "$id") || return 1
            [[ -n $name ]] || return 1
            grep -Fq " Container ${name#/} Running " <<< " $(tr -s "[:space:]" " " <<< "$plan") " || {
                echo "Cannot confirm unchanged configuration for $service." >&2
                return 1
            }
            ref=$(docker inspect -f "{{.Config.Image}}" "$id") || return 1
            configured=$(docker compose config --format json | python3 -c \
                "import json,sys; print(json.load(sys.stdin)[\"services\"][sys.argv[1]][\"image\"])" "$service") || return 1
            [[ $ref == "$configured" ]] || {
                echo "Pending image change for $service." >&2
                return 1
            }
            active=$(docker inspect -f "{{.Image}}" "$id") || return 1
            resolved=$(docker image inspect -f "{{.Id}}" "$configured") || return 1
            [[ -n $active && $active == "$resolved" ]] || {
                echo "Local image differs from running image for $service." >&2
                return 1
            }
        done
    }
    if (( ${#targets[@]} )) && ! check_deployment; then
        echo "Renewal blocked. Reconcile configuration and images, then retry the renewed lineage." >&2
        exit 1
    fi
    chmod 600 "$stage/privkey.pem"
    chmod 644 "$stage/fullchain.pem" "$stage/chain.pem"

    # A live TLS handshake verifies key access even in minimal images without a shell.
    declare -A ports=([owsec]=16001 [owgw]="16002 16003" [owfms]=16004
        [owprov]=16005 [owsub]=16006 [owanalytics]=16009 [owgw-ui]=443 [owprov-ui]=8443)

    check_tls() {
        local port peer
        for port in ${ports[$1]}; do
            peer=$(timeout 4 openssl s_client -connect "127.0.0.1:$port" -servername "$domain" \
                -verify_hostname "$domain" -verify_return_error </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 2>/dev/null) || return 1
            [[ $peer == "$expected" ]] || return 1
        done
    }

    recreate() {
        local service expected deadline
        expected=$(openssl x509 -in certs/restapi-public-cert.pem -noout -fingerprint -sha256) || return 1
        docker compose up -d --no-deps --no-build --force-recreate --pull never "${targets[@]}" || return 1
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
  ' mango-cert-deploy "$project" "$domain" "$compose_project"
