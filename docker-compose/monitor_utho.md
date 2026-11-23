# OWGW monitor: PR #71 memory ownership fields

The read-only `docker-compose/monitor_utho.py` monitor writes a per-run CSV
and unfiltered JSONL diagnostic responses. Previous reports are never overwritten.

New fields from OWGW's internal diagnostics, when available:
- AP server pending sessions, registered devices, queued/scheduled cleanup
- Telemetry endpoint reservations, associations, connected/unused clients
- Outstanding commands, RADIUS accounting sessions, UI WebSocket clients
- Linux smaps_rollup RSS/PSS/anonymous/private-dirty/private-clean bytes
- glibc mallinfo2 used/free/mmap bytes (not exact live allocation size)
- Logging queue-full drop count and telemetry notification queue counters

Missing fields are recorded as empty CSV values, not inferred zeros. Older OWGW
images therefore remain usable. Complete responses remain in JSONL.

## Optional OWLS Docker lifecycle monitoring

Add `--simulator-container NAME` (from `docker ps -a --format '{{.Names}}'`)
to inspect the OWLS container every 30 seconds. This records status,
start/finish timestamps, exit code, OOMKilled and restart count and reports
transitions/restarts as warnings. It does NOT determine whether an OWLS
simulation job was cancelled or failed inside a still-running service.

The script never starts/stops APs, OWGW, OWLS or Docker containers.
Use normal TLS verification or an explicit trusted CA except on trusted
local Docker networks where `--diag-insecure` is intentionally chosen.

A running Python monitor loads its code once: install the updated file after
the current run ends. The previous JSONL already contains raw diagnostic data.

## Concise terminal output

The periodic status line includes memory and activity counters but omits
repetitive `AP_source`, `sim=not-monitored`, and `diag=ok` labels.
AP count provenance, diagnostic state and optional simulator Docker state remain
in CSV/JSONL on every sample. Terminal notices appear only when the AP count
source changes, diagnostics fail or recover, or the inspected simulator Docker
container exits, restarts or reports an OOM event.

Open file descriptors (`fd`) remain visible in every periodic terminal line; this
is important for detecting socket/FD retention during high-connection tests.
