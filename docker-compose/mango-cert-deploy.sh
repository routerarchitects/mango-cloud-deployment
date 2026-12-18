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
    mv -fT "$stage/privkey.pem" certs/restapi-public-key.pem
    mv -fT "$stage/fullchain.pem" certs/restapi-public-cert.pem
    mv -fT "$stage/chain.pem" certs/restapi-public-ca.pem
    if (( ${#targets[@]} )); then
      docker compose up -d --no-deps --force-recreate --pull never "${targets[@]}"
    fi
    echo "Installed certificate for $2. Recreated: ${targets[*]:-none}"
  ' mango-cert-deploy "$project" "$domain"
