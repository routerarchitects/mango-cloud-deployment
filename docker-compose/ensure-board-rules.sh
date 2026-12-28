#!/usr/bin/env bash
# Standard Compose PostgreSQL deployment only. External writers must be paused.
set -euo pipefail
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
sql="$script_dir/ensure-board-rules.sql"
[[ -r $sql && -f docker-compose.yml ]] || {
    echo "Run from the live docker-compose directory with the release SQL available." >&2
    exit 1
}

# A staged checkout can have a different .env. Keep Compose in the caller's
# directory and reject a project override that selects another checkout.
db=$(docker compose ps -q postgresql)
[[ -n $db && $db != *$'\n'* ]] || {
    echo "Expected exactly one running PostgreSQL container in the live project." >&2
    exit 1
}
project=$(docker inspect -f '{{ index .Config.Labels "com.docker.compose.project" }}' "$db")
workdir=$(docker inspect -f '{{ index .Config.Labels "com.docker.compose.project.working_dir" }}' "$db")
[[ $project =~ ^[a-z0-9][a-z0-9_-]*$ && $workdir == /* && $workdir -ef . ]] || {
    echo "Cannot confirm PostgreSQL belongs to this directory. Check the project and working directory." >&2
    exit 1
}
writers=$(docker ps -q --filter "label=com.docker.compose.project=$project" \
    --filter "label=com.docker.compose.service=owanalytics")
if [[ -n $writers ]]; then
    echo "Stop all OWAnalytics instances in $project before applying board rules." >&2
    exit 1
fi

# Pin execution to the inspected container even if Compose configuration changes.
echo "Applying board rules to project $project, PostgreSQL container $db"
docker exec -i "$db" sh -ec '
    exec psql -X -v ON_ERROR_STOP=1 -U "${OWANALYTICS_DB_USER:?}" -d "${OWANALYTICS_DB:?}"
' < "$sql"
echo "Verified board venue constraint and unique index."
