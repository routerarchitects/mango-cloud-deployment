#!/usr/bin/env bash
# Run with bash tests/board-rules.sh from the Mango Cloud deployment repository.
# Uses only a disposable PostgreSQL container, with no published ports or project
# volumes. Each case resets its own simplified boards table so failures cannot
# silently change the starting data of the following case.
#
# Flow: start PostgreSQL -> run each registered case -> report -> clean up.
# Exit codes: 0 all passed, 1 test failure, 2 setup/cleanup error.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
sql=docker-compose/ensure-board-rules.sql
total=0 passed=0 failed=0
id=''
work=$(mktemp -d)
line='------------------------------------------------------------'
green='' red='' yellow='' blue='' reset=''
if [[ -t 1 && -z ${NO_COLOR+x} ]]; then
    green=$'\033[32m'; red=$'\033[31m'; yellow=$'\033[33m'
    blue=$'\033[36m'; reset=$'\033[0m'
fi

header() { printf '\n%s\n  %s\n%s\n' "$line" "$1" "$line"; }
info() { printf '%s[INFO]%s %s\n' "$blue" "$reset" "$1"; }
expected() { printf '%s[EXPECTED ERROR]%s %s\n' "$yellow" "$reset" "$1"; }
abort() { printf '[ERROR] %s\n' "$1" >&2; exit 2; }
cleanup() {
    local rc=$?
    if [[ -n $id ]] && ! docker rm -f "$id" >/dev/null; then
        echo "Could not remove test container $id" >&2
        rc=2
    fi
    rm -rf -- "$work"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Run each case with strict error handling in a separate shell. The parent
# collects the result and continues so the summary includes every case.
run_test() {
    local title=$1 fn=$2 number rc
    total=$((total + 1))
    printf -v number 'TC-%02d' "$total"
    header "$number | $title"
    set +e
    ( set -euo pipefail; "$fn" ) >"$work/case.log" 2>&1
    rc=$?
    set -e
    cat "$work/case.log"
    if (( rc == 0 )); then
        passed=$((passed + 1))
        printf '%s[PASS]%s %s | %s\n' "$green" "$reset" "$number" "$title"
    else
        failed=$((failed + 1))
        printf '%s[FAIL]%s %s | %s (exit %d)\n' "$red" "$reset" "$number" "$title" "$rc"
    fi
}

# Verbose errors include SQLSTATE. A connection error must never count as a
# successful rejection of invalid data.
db() {
    docker exec -i "$id" psql -X -q -U postgres -v ON_ERROR_STOP=1 -v VERBOSITY=verbose "$@"
}
legacy_table() {
    # Only the test database is reset. The migration never drops customer data.
    db -c 'SET client_min_messages TO warning; DROP TABLE IF EXISTS boards; CREATE TABLE boards (venuelist text)'
}
migrate() { db < "$sql"; }
venue='abcdefab-1234-4567-8901-123456789abc'
payload="[{\"id\":\"$venue\"}]"
insert="INSERT INTO boards VALUES ('$payload')"
empty='[]'

# Read back the stored JSON. Row numbers are display labels, not board IDs.
show_boards() {
    local count rows
    count=$(db -Atc 'SELECT count(*) FROM boards')
    printf '[%s] Boards: %s\n' "$1" "$count"
    if (( count > 0 )); then
        rows=$(db -Atc 'SELECT venuelist FROM boards ORDER BY venuelist')
        printf '%s\n' "$rows" | awk '{printf "  Row %d  venuelist = %s\n", NR, $0}'
    fi
}
assert_value() {
    local actual
    actual=$(db -Atc "$1")
    printf '  %-30s expected = %s | actual = %s\n' "$3" "$2" "$actual"
    if [[ $actual != "$2" ]]; then
        printf 'Expected [%s], got [%s] for %s\n' "$2" "$actual" "$1" >&2
        return 1
    fi
}
check_error() {
    local log=$1 code=$2 rule=$3
    if ! grep -Fq "$code:" "$log" || ! grep -Fq "$rule" "$log"; then
        cat "$log" >&2
        echo "Expected PostgreSQL error $code for $rule" >&2
        return 1
    fi
    case "$code" in
        23505) expected "Duplicate venue rejected ($code, $rule)." ;;
        23514) expected "Empty venue list rejected ($code, $rule)." ;;
    esac
}
verify_rules() {
    assert_value "SELECT count(*) FROM pg_constraint WHERE conrelid='public.boards'::regclass
        AND conname='boards_single_venue_valid' AND convalidated" 1 "Valid venue rule installed"
    assert_value "SELECT count(*) FROM pg_index WHERE indrelid='public.boards'::regclass
        AND indexrelid=to_regclass('public.boards_one_primary_venue_idx')
        AND indisunique AND indisvalid" 1 "Unique venue index installed"
}

fresh() {
    info "Install and verify both rules on an empty table."
    legacy_table
    show_boards BEFORE
    migrate
    show_boards AFTER
    verify_rules
}
repeat_migration() {
    info "Apply the migration twice. Existing rules must remain valid."
    legacy_table
    migrate
    show_boards "AFTER FIRST RUN"
    verify_rules
    migrate
    show_boards "AFTER SECOND RUN"
    verify_rules
}
concurrent() {
    local first second wins=0 rejected=''
    info "Two requests compete for the same venue. Exactly one must succeed."
    legacy_table
    migrate
    show_boards BEFORE
    echo "[INPUT] Both requests submit venuelist = $payload"
    db -c "BEGIN; $insert; SELECT pg_sleep(1); COMMIT" >"$work/first" 2>&1 & first=$!
    db -c "$insert" >"$work/second" 2>&1 & second=$!
    if wait "$first"; then
        wins=$((wins+1))
        echo "[ACTUAL] Request 1 succeeded"
    else
        rejected=$work/first
        echo "[ACTUAL] Request 1 failed"
    fi
    if wait "$second"; then
        wins=$((wins+1))
        echo "[ACTUAL] Request 2 succeeded"
    else
        rejected=$work/second
        echo "[ACTUAL] Request 2 failed"
    fi
    show_boards AFTER
    echo "[ACTUAL] Successful requests: $wins of 2"
    if (( wins != 1 )); then
        cat "$work/first" "$work/second"
        echo "Expected one successful insert, got $wins."
        return 1
    fi
    check_error "$rejected" 23505 boards_one_primary_venue_idx
    assert_value 'SELECT count(*) FROM boards' 1 "Stored board count"
}
empty_venue() {
    info "Reject a board with an empty venue list."
    legacy_table
    migrate
    show_boards BEFORE
    echo "[INPUT] venuelist = $empty"
    if db -c "INSERT INTO boards VALUES ('$empty')" >"$work/empty" 2>&1; then
        echo "Unexpectedly accepted an empty venue list."
        return 1
    fi
    show_boards AFTER
    check_error "$work/empty" 23514 boards_single_venue_valid
    assert_value 'SELECT count(*) FROM boards' 0 "Stored board count"
}
conflicting_upgrade() {
    local before after
    info "Simulate two legacy boards for one venue. Verify rollback preserves both."
    legacy_table
    db -c "$insert"
    db -c "$insert"
    show_boards BEFORE
    before=$(db -Atc 'SELECT venuelist FROM boards ORDER BY venuelist')
    if migrate >"$work/conflict" 2>&1; then
        echo "Unexpectedly accepted duplicate legacy venues."
        return 1
    fi
    show_boards "AFTER ROLLBACK"
    check_error "$work/conflict" 23505 boards_one_primary_venue_idx
    assert_value 'SELECT count(*) FROM boards' 2 "Stored board count"
    after=$(db -Atc 'SELECT venuelist FROM boards ORDER BY venuelist')
    [[ $before == "$after" ]] || { echo "Stored venue data changed."; return 1; }
    echo "[ACTUAL] Both original venue lists preserved."
    assert_value "SELECT count(*) FROM pg_constraint WHERE conrelid='public.boards'::regclass
        AND conname='boards_single_venue_valid'" 0 "CHECK rules remaining"
    assert_value "SELECT to_regclass('public.boards_one_primary_venue_idx') IS NULL" t "Index absent (t = yes)"
}
clean_upgrade() {
    local before after
    info "Upgrade a valid legacy board and verify its venue is unchanged."
    legacy_table
    db -c "$insert"
    show_boards BEFORE
    before=$(db -Atc 'SELECT venuelist FROM boards')
    migrate
    show_boards AFTER
    verify_rules
    assert_value 'SELECT count(*) FROM boards' 1 "Stored board count"
    assert_value 'SELECT venuelist FROM boards' "$before" "Stored venue list"
}

[[ -r $sql ]] || abort "Missing migration file: $sql"
info "Starting isolated PostgreSQL 15 test container..."
id=$(docker run -d --rm --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15.0) ||
    abort "Could not start PostgreSQL. Check Docker access."
for i in {1..60}; do
    if docker exec "$id" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
    sleep 1
done
docker exec "$id" pg_isready -h 127.0.0.1 -U postgres >/dev/null ||
    abort "PostgreSQL did not become ready."

# Add or remove run_test lines here. Numbering and totals adjust automatically.
run_test "Fresh database migration" fresh
run_test "Repeated migration" repeat_migration
run_test "Concurrent duplicate board prevention" concurrent
run_test "Empty venue list rejection" empty_venue
run_test "Conflicting data and rollback" conflicting_upgrade
run_test "Valid existing data migration" clean_upgrade

header "TEST SUMMARY"
printf 'Total: %d | %sPassed: %d%s | %sFailed: %d%s\n' \
    "$total" "$green" "$passed" "$reset" "$red" "$failed" "$reset"
echo "$line"
(( total > 0 )) || abort "No tests registered."
if (( failed > 0 )); then exit 1; fi
