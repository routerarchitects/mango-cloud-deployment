#!/usr/bin/env bash
# Run from the deployment host using standard public port mappings.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
host=${1:?Pass the public DNS hostname}
expected=$(openssl x509 -in certs/restapi-public-cert.pem -noout -fingerprint -sha256)
for port in 443 8443 16001 16002 16003 16004 16005 16006 16009; do
    echo "Checking $host on $port"
    actual=$(timeout 10 openssl s_client -connect "127.0.0.1:$port" -servername "$host" \
        -verify_hostname "$host" -verify_return_error </dev/null |
        openssl x509 -noout -fingerprint -sha256)
    [[ $actual == "$expected" ]] || { echo "Certificate mismatch on $port" >&2; exit 1; }
done
