#!/usr/bin/env bash
# Standard Compose PostgreSQL deployment only. External writers must be paused.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
running=$(docker compose ps --status running --services)
if grep -Fxq owanalytics <<<"$running"; then
    echo "Stop all OWAnalytics instances before applying board rules." >&2
    exit 1
fi
docker compose exec -T postgresql sh -ec '
    exec psql -X -v ON_ERROR_STOP=1 -U "${OWANALYTICS_DB_USER:?}" -d "${OWANALYTICS_DB:?}"
' < ensure-board-rules.sql
echo "Verified board venue constraint and unique index."
