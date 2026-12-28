#!/usr/bin/env bash
# Compare against the saved pre-upgrade list. Exclude the one-shot initialization job.
set -euo pipefail
state=${1:?Pass the saved list of running services}
[[ -s $state ]] || exit 1
for attempt in {1..60}; do
    running=$(docker compose ps --services --status running | sort -u)
    if { [[ ${2:-} == --dependencies-only ]] || diff -u "$state" <(echo "$running") >/dev/null; } &&
        docker compose exec -T postgresql pg_isready -U postgres >/dev/null &&
        timeout --foreground -k 5s 10s docker compose exec -T kafka /opt/bitnami/kafka/bin/kafka-topics.sh \
            --bootstrap-server localhost:9092 --list </dev/null >/dev/null; then
        echo "PostgreSQL and Kafka checks passed. Verify application endpoints next."
        exit 0
    fi
    sleep 2
done
docker compose ps -a >&2
diff -u "$state" <(echo "$running") >&2 || true
echo "Service state or dependency check failed. Inspect Compose logs before reopening traffic." >&2
exit 1
