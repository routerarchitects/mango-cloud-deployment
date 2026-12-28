#!/usr/bin/env bash
# Exercise the real helper against two disposable Compose projects. No host ports.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
lab=$(mktemp -d)
unset COMPOSE_PROJECT_NAME COMPOSE_FILE COMPOSE_ENV_FILES COMPOSE_PROFILES
live=$lab/live
stage=$lab/stage
mkdir "$live" "$stage"
cleanup() {
    for dir in "$live" "$stage"; do
        if [[ -f $dir/docker-compose.yml ]]; then
            (cd "$dir" && docker compose down -v) || echo "Check cleanup in $dir" >&2
        fi
    done
    rm -rf -- "$lab"
}
trap cleanup EXIT
cp "$root"/docker-compose/ensure-board-rules.{sh,sql} "$stage/"
helper=$stage/ensure-board-rules.sh
query() {
    docker compose exec -T postgresql psql -XAt -v ON_ERROR_STOP=1 -U postgres -d owanalytics -c "$1"
}
rules() {
    query "SELECT (SELECT count(*) FROM pg_constraint WHERE conrelid='public.boards'::regclass
        AND conname='boards_single_venue_valid') +
        (to_regclass('public.boards_one_primary_venue_idx') IS NOT NULL)::int"
}
for dir in "$live" "$stage"; do
    cd "$dir"
    echo "COMPOSE_PROJECT_NAME=board_${dir##*/}_${BASHPID}_${RANDOM}" > .env
    cat > docker-compose.yml <<'YAML'
services:
  postgresql:
    image: postgres:15.0
    environment:
      POSTGRES_HOST_AUTH_METHOD: trust
      POSTGRES_DB: owanalytics
      OWANALYTICS_DB: owanalytics
      OWANALYTICS_DB_USER: postgres
    healthcheck:
      test: ["CMD", "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-d", "owanalytics"]
      interval: 1s
      timeout: 3s
      retries: 60
  owanalytics:
    image: postgres:15.0
    command: ["sleep", "infinity"]
networks:
  default:
    internal: true
YAML
    docker compose up -d --wait postgresql
    query 'CREATE TABLE public.boards (id text PRIMARY KEY, venuelist text)'
done

cd "$live"
query "INSERT INTO public.boards VALUES ('legacy', '[{\"id\":\"abcdefab-1234-4567-8901-123456789abc\"}]')"
before=$(query 'SELECT * FROM public.boards')
docker compose up -d --wait owanalytics
if bash "$helper" > "$lab/error" 2>&1; then exit 1; fi
grep -F 'Stop all OWAnalytics' "$lab/error"
[[ $(rules) == 0 ]]
docker compose stop owanalytics
# Even an explicit project override must not redirect SQL to the other checkout.
if COMPOSE_PROJECT_NAME=$(cut -d= -f2 "$stage/.env") bash "$helper" > "$lab/error" 2>&1; then exit 1; fi
grep -F 'Cannot confirm PostgreSQL' "$lab/error"
[[ $(rules) == 0 ]]
bash "$helper"
[[ $(rules) == 2 && $(query 'SELECT * FROM public.boards') == "$before" ]]
bash "$helper"
[[ $(rules) == 2 && $(query 'SELECT * FROM public.boards') == "$before" ]]
echo "PASS: writer block, wrong directory, staged upgrade, repeat and row preservation"
cd "$stage"
[[ $(rules) == 0 && $(query 'SELECT count(*) FROM public.boards') == 0 ]]
bash ensure-board-rules.sh
[[ $(rules) == 2 && $(query 'SELECT count(*) FROM public.boards') == 0 ]]
echo "PASS: staged database untouched by upgrade, fresh installation succeeded"
