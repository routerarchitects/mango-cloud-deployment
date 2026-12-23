#!/bin/bash
# Exercise the unprivileged part of the hook without Docker or Certbot.
set -euo pipefail
hook=$(realpath "$(dirname "$0")/../docker-compose/mango-cert-deploy.sh")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir certs bin
touch docker-compose.yml
sed -n '/runuser -u /,/^  .* mango-cert-deploy /{ /runuser -u /d; / mango-cert-deploy /d; p; }' "$hook" > worker
grep -q 'trap finish' worker
sed -i "s/SECONDS + 120/SECONDS + 0/" worker
export PATH="$tmp/bin:$PATH"
cat >bin/docker <<'MOCK'
#!/bin/bash
case "$2" in
    ps) echo "${running:-}" ;;
    up)
        [[ ${!#} == owsec ]] || exit 2
        echo up >>calls
        [[ $fault != permanent ]] || exit 1
        [[ $fault != once || $(wc -l <calls) -gt 1 ]] ;;
esac
MOCK
cat >bin/mv <<'MOCK'
#!/bin/bash
if [[ $fault == move && $2 == */fullchain.pem ]]; then exit 1; fi
exec /bin/mv "$@"
MOCK
cat >bin/openssl <<'MOCK'
#!/bin/bash
if [[ $1 == s_client ]]; then
    if [[ $fault == stale && $(wc -l <calls) == 1 ]]; then exit 1; fi
    cat certs/restapi-public-cert.pem
else
    exec /usr/bin/openssl "$@"
fi
MOCK
chmod +x bin/*
deploy() {
    tar cf - fullchain.pem chain.pem privkey.pem | bash -euo pipefail worker "$tmp" example.org
}
issue() {
    openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=example.org -days 2 \
        -keyout privkey.pem -out fullchain.pem 2>/dev/null
    cp fullchain.pem chain.pem
}
export fault=none running=""
issue
deploy
[[ $(stat -c %a certs/restapi-public-key.pem) == 600 ]]
sha256sum certs/*.pem >previous
issue
running=owsec
for fault in move once stale permanent; do
    : >calls
    if deploy; then exit 1; fi
    sha256sum -c previous
    if [[ $fault == move ]]; then
        [[ ! -s calls ]]
    else
        [[ $(wc -l <calls) == 2 ]]
    fi
done
cmp certs/.renew.*/old/restapi-public-key.pem certs/restapi-public-key.pem
fault=none
deploy
cmp fullchain.pem certs/restapi-public-cert.pem
