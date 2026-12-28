#!/usr/bin/env bash
# Real OpenSSL trust/handshake checks with a simulated Compose CLI and local TLS server.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
# Pass --compose to also exercise Docker with a disposable BusyBox project.
if [[ ${1:-} == --compose ]]; then
    docker_cli=$(command -v docker) || { echo "Docker CLI required" >&2; exit 1; }
    docker compose version
fi
export lab
lab=$(mktemp -d)
trap 'if [[ -n ${server:-} ]]; then kill "$server" 2>/dev/null || true; fi; rm -rf "$lab"' EXIT
cd "$lab"
mkdir bin certs lineage empty
touch docker-compose.yml
export SSL_CERT_FILE="$lab/root.pem" SSL_CERT_DIR="$lab/empty" PATH="$lab/bin:$PATH"
generate_ca() {
    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$1" \
        -addext basicConstraints=critical,CA:TRUE -keyout "$1.key" -out "$1.pem" 2>/dev/null
}
generate_ca root
generate_ca foreign
issue_cert() {
    local name=$1 issuer=$2 ext=$3
    openssl req -newkey rsa:2048 -nodes -subj "/CN=$name" -keyout "$name.key" -out "$name.csr" 2>/dev/null
    openssl x509 -req -in "$name.csr" -CA "$issuer.pem" -CAkey "$issuer.key" -CAcreateserial \
        -days 1 -extfile "$ext" -out "$name.pem" 2>/dev/null
}
echo 'basicConstraints=critical,CA:TRUE' > ca.ext
issue_cert intermediate root ca.ext
issue_cert other root ca.ext
issue_cert untrusted foreign ca.ext
printf 'subjectAltName=DNS:cloud.example.test\nextendedKeyUsage=serverAuth\n' > server.ext
issue_cert old intermediate server.ext
issue_cert new intermediate server.ext
issue_cert bad untrusted server.ext
sed s/cloud.example/wrong.example/ server.ext > wrong.ext
issue_cert wrong intermediate wrong.ext
sed s/serverAuth/clientAuth/ server.ext > client.ext
issue_cert client intermediate client.ext

# Serve the installed bundle. Fault injection can omit the intermediate on
# the new endpoint only, or continue to omit it through recovery.
cat > server.py <<'PY'
from pathlib import Path
import socket, ssl
s = socket.socket()
s.bind(("127.0.0.1", 0))
s.listen()
Path("port").write_text(str(s.getsockname()[1]))
while True:
    conn, _ = s.accept()
    with conn:
        try:
            cert = Path("certs/restapi-public-cert.pem")
            mode = Path("mode").read_text().strip()
            if mode == "broken" or (mode == "incomplete" and cert.read_bytes().startswith(Path("new.pem").read_bytes())):
                Path("leaf.pem").write_bytes(cert.read_bytes().split(b"-----END CERTIFICATE-----")[0] + b"-----END CERTIFICATE-----\n")
                cert = Path("leaf.pem")
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(cert, "certs/restapi-public-key.pem")
            with context.wrap_socket(conn, server_side=True) as tls:
                tls.unwrap().close()
        except (OSError, ssl.SSLError):
            pass
PY
python3 server.py &
server=$!
for i in {1..50}; do [[ -s port ]] && break; sleep .1; done
port=$(cat port)
# Replace only the privileged paths, target port, and readiness timeout.
sed -e "s|/etc/mango-cloud/deployment.conf|$lab/config|" \
    -e "s|/etc/letsencrypt/live/\$domain|$lab/lineage|" \
    -e "s/16001/$port/g" -e 's/SECONDS + 120/SECONDS + 0/' \
    "$root/docker-compose/mango-cert-deploy.sh" > hook
printf '%s\n' test "$lab" cloud.example.test live > config
export RENEWED_LINEAGE="$lab/lineage"
cat > bin/runuser <<'SH'
#!/bin/bash
shift 3
exec "$@"
SH
cat > bin/docker <<'SH'
#!/bin/bash
set -eu
[[ $COMPOSE_PROJECT_NAME == live && $PWD == "$lab" ]] || exit 1
case "$*" in
    "compose config -q") ;;
    "compose config --format json")
        tag=v1.0.0
        if [[ $(cat mode) == tag ]]; then tag=v1.0.1; fi
        printf '{"services":{"owsec":{"image":"owsec:%s"}}}\n' "$tag" ;;
    "compose ps --services --status running") printf 'owsec\npostgresql\nkafka\n' ;;
    "compose --dry-run --progress plain up -d --no-deps --no-build --pull never owsec")
        case $(cat mode) in
            config) echo 'DRY-RUN MODE - Container live-owsec-1 Recreate' ;;
            unknown) echo 'Unexpected output' ;;
            *) echo 'DRY-RUN MODE -  Container live-owsec-1  Running' ;;
        esac ;;
    "compose ps -q owsec") echo abc ;;
    "inspect -f "*working_dir*) echo "$lab" ;;
    "inspect -f {{.Name}} abc") echo /live-owsec-1 ;;
    "inspect -f {{.Config.Image}} abc") echo owsec:v1.0.0 ;;
    "inspect -f {{.Image}} abc") echo sha256:old ;;
    "image inspect -f {{.Id}} owsec:v1.0.0")
        if [[ $(cat mode) == image ]]; then echo sha256:new; else echo sha256:old; fi ;;
    "compose up "*) echo "$*" >> actions
        [[ $* == "compose up -d --no-deps --no-build --force-recreate --pull never owsec" ]] ;;
    *) echo "Unexpected command $*" >&2; exit 1 ;;
esac
SH
chmod +x bin/*
stage() {
    cp "$1.key" lineage/privkey.pem
    cat "$1.pem" "$2.pem" > lineage/fullchain.pem
    cp "$2.pem" lineage/chain.pem
}
stage old intermediate
cp lineage/privkey.pem certs/restapi-public-key.pem
cp lineage/fullchain.pem certs/restapi-public-cert.pem
cp lineage/chain.pem certs/restapi-public-ca.pem
sha256sum certs/*.pem > old.sum
reject() {
    : > actions
    echo "$1" > mode
    if bash hook > log 2>&1; then echo "Unexpected success: $1"; exit 1; fi
    sha256sum -c old.sum --quiet
    [[ $(wc -l < actions) == "${2:-0}" ]] || { cat log; exit 1; }
    echo "PASS $1"
}
stage new intermediate
cp new.pem lineage/fullchain.pem
reject missing-intermediate
stage new intermediate
cp other.pem lineage/chain.pem
reject mismatched-chain
stage new other
reject unrelated-issuer
stage bad untrusted
reject untrusted-root
stage wrong intermediate
reject wrong-hostname
stage client intermediate
reject wrong-purpose
stage new intermediate
for mode in tag config image unknown; do reject "$mode"; done
# Hold the same directory lock as the upgrade shell.
exec 8<certs
flock -n 8
reject maintenance
grep -q 'Maintenance or renewal' log
exec 8<&-
reject incomplete 2
grep -q 'Restoring previous' log
if grep -q 'Recovery incomplete' log; then cat log; exit 1; fi
reject broken 2
grep -q 'Recovery incomplete' log
test -s certs/.renew.*/old/restapi-public-key.pem
echo normal > mode
: > actions
bash hook > log 2>&1 || { cat log; exit 1; }
[[ $(wc -l < actions) == 1 ]]
cmp lineage/fullchain.pem certs/restapi-public-cert.pem
cmp lineage/privkey.pem certs/restapi-public-key.pem
cmp lineage/chain.pem certs/restapi-public-ca.pem
echo "PASS reconciled retry and verified rotation of running target only"

if [[ ${1:-} == --compose ]]; then
    # Only runuser is stubbed here. Use real Compose reconciliation and
    # disposable local image aliases, with the same loopback TLS fixture.
    rm bin/docker
    hash -r
    unset COMPOSE_FILE COMPOSE_ENV_FILES COMPOSE_PROFILES
    export COMPOSE_PROJECT_NAME="mango_cert_${BASHPID}_${RANDOM}"
    printf '%s\n' test "$lab" cloud.example.test "$COMPOSE_PROJECT_NAME" > config
    image="local/$COMPOSE_PROJECT_NAME"
    live_compose() { "$docker_cli" compose -p "$COMPOSE_PROJECT_NAME" -f "$lab/docker-compose.yml" "$@"; }
    cat > docker-compose.yml <<YAML
services:
  owsec:
    image: $image:v1.0.0
    command: ["sleep", "3600"]
    env_file: service.env
    network_mode: none
  owgw:
    image: $image:v1.0.0
    command: ["sleep", "3600"]
    network_mode: none
YAML
    echo 'EXAMPLE=original' > service.env
    "$docker_cli" image inspect busybox:1.36 >/dev/null 2>&1 || "$docker_cli" pull busybox:1.36
    cleanup_project() {
        live_compose down -v || echo "Check cleanup for $COMPOSE_PROJECT_NAME" >&2
        "$docker_cli" image rm "$image:v1.0.0" "$image:v1.0.1" || true
    }
    trap 'cleanup_project; kill "$server" 2>/dev/null || true; rm -rf "$lab"' EXIT
    for tag in v1.0.0 v1.0.1; do "$docker_cli" tag busybox:1.36 "$image:$tag"; done
    live_compose up -d --pull never owsec
    live_compose create --pull never owgw
    active=$(live_compose ps -q owsec)
    stopped=$(live_compose ps -aq owgw)
    [[ -n $active && -n $stopped ]]
    stage old intermediate
    sha256sum certs/*.pem > old.sum
    sed -i s/v1.0.0/v1.0.1/g docker-compose.yml
    reject compose-tag
    sed -i s/v1.0.1/v1.0.0/g docker-compose.yml
    echo 'EXAMPLE=pending' > service.env
    reject compose-config
    echo 'EXAMPLE=original' > service.env
    [[ $(live_compose ps -q owsec) == "$active" ]]
    bash hook > log 2>&1 || { cat log; exit 1; }
    cmp lineage/fullchain.pem certs/restapi-public-cert.pem
    after=$(live_compose ps -q owsec)
    [[ -n $after && $after != "$active" ]]
    [[ $(live_compose ps -aq owgw) == "$stopped" && -z $(live_compose ps -q owgw) ]]
    echo "PASS real Compose drift protection, retry and stopped-service preservation"
fi
