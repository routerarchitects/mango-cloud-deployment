#!/usr/bin/env bash
# Disposable database only. No deployment volumes or host ports.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
sql=docker-compose/ensure-board-rules.sql
id=$(docker run -d --rm --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15.0)
trap 'docker rm -f "$id" >/dev/null' EXIT
db() { docker exec -i "$id" psql -X -U postgres -v ON_ERROR_STOP=1 "$@"; }
for i in {1..60}; do
    docker exec "$id" pg_isready -h 127.0.0.1 -U postgres >/dev/null && break
    sleep 1
done
db -c 'CREATE TABLE boards (venuelist text)'
db < "$sql"
db < "$sql"
insert="INSERT INTO boards VALUES ('[{\"id\":\"abcdefab-1234-4567-8901-123456789abc\"}]')"
db -c "BEGIN; $insert; SELECT pg_sleep(1); COMMIT" & first=$!
db -c "$insert" & second=$!
wins=0
if wait "$first"; then wins=$((wins+1)); fi
if wait "$second"; then wins=$((wins+1)); fi
[[ $wins == 1 && $(db -Atc 'SELECT count(*) FROM boards') == 1 ]]
if db -c "INSERT INTO boards VALUES ('[]')"; then exit 1; fi
db -c 'DROP TABLE boards; CREATE TABLE boards (venuelist text)'
db -c "$insert"
db -c "$insert"
if db < "$sql"; then exit 1; fi
[[ $(db -Atc 'SELECT count(*) FROM boards') == 2 ]]
[[ $(db -Atc "SELECT count(*) FROM pg_constraint WHERE conrelid='boards'::regclass") == 0 ]]
db -c 'TRUNCATE boards'
db -c "$insert"
db < "$sql"
[[ $(db -Atc 'SELECT count(*) FROM boards') == 1 ]]
echo "Fresh, repeated, concurrent, conflicting and clean upgrade cases passed."
