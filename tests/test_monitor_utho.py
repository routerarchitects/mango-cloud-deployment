"""Standalone tests; no Docker access or HTTP credentials needed."""
import importlib.util
from pathlib import Path
import unittest
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[1] / "docker-compose" / "monitor_utho.py"
spec = importlib.util.spec_from_file_location("monitor_utho", str(SCRIPT))
monitor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(monitor)


class MonitorDiagnosticsTests(unittest.TestCase):
    def test_ownership_and_smaps_columns(self):
        snapshot = {"memoryDiagnostics": {
            "connections": {"activeBeforeDestructorApprox": 50},
            "applicationOwnership": {
                "apServer": {"pendingSessions": 11, "registeredDevices": 7,
                             "queuedCleanup": 4, "scheduledCleanup": 5},
                "telemetry": {"unusedReservations": 3, "connectedClients": 2,
                              "endpointSerials": 4, "endpointAssociations": 5,
                              "clientEntries": 6},
                "outstandingCommands": 8,
                "radius": {"devices": 9, "sessions": 10},
                "ui": {"clientEntries": 12, "pendingRemoval": 13},
            },
            "smapsRollup": {"rssBytes": 10485760, "anonymousBytes": 5242880,
                           "privateDirtyBytes": 4194304, "pssBytes": 7340032},
            "glibcMallinfo2": {"arenaFreeBytes": 2097152, "arenaUsedBytes": 1048576},
            "logging": {"queueFullDroppedTotal": 24, "pendingAdmissionSlots": 10},
            "queues": {"telemetry": {"retainedNotifications": 42}},
        }}
        row = monitor.extract_memory_diagnostics(snapshot)
        self.assertEqual(row["ap_server_pending_sessions"], 11)
        self.assertEqual(row["ap_server_registered_devices"], 7)
        self.assertEqual(row["telemetry_unused_reservations"], 3)
        self.assertEqual(row["outstanding_commands"], 8)
        self.assertEqual(row["radius_sessions"], 10)
        self.assertEqual(row["ui_client_entries"], 12)
        self.assertEqual(row["smaps_rss_mib"], 10.0)
        self.assertEqual(row["smaps_private_dirty_mib"], 4.0)
        self.assertEqual(row["glibc_arena_free_mib"], 2.0)
        self.assertEqual(row["logging_queue_full_dropped_total"], 24)
        self.assertEqual(row["telemetry_queue_pending"], 42)
        self.assertEqual(row["aps_active_approx"], 50)
        all_fields = monitor.output_fields()
        self.assertEqual(len(all_fields), len(set(all_fields)))
        self.assertTrue(set(row).issubset(set(all_fields)))

    def test_legacy_diagnostics_and_invalid_fields(self):
        row = monitor.extract_memory_diagnostics({"memoryDiagnostics": {
            "connections": {"activeBeforeDestructorApprox": 1},
            "queues": {"kafka": {"retainedNotifications": 2}},
            "smapsRollup": "unavailable",
            "applicationOwnership": {"outstandingCommands": False},
        }})
        self.assertEqual(row["aps_active_approx"], 1)
        self.assertEqual(row["kafka_queue_pending"], 2)
        self.assertIsNone(row["ap_server_pending_sessions"])
        self.assertIsNone(row["outstanding_commands"])
        self.assertIsNone(row["smaps_rss_mib"])
        self.assertEqual(monitor.extract_memory_diagnostics(None), {})

    def test_docker_inspect_includes_failure_metadata(self):
        response = mock.Mock(returncode=0, stdout=__import__("json").dumps([{
            "State": {"Pid": 0, "Status": "exited", "ExitCode": 137,
                      "OOMKilled": True, "StartedAt": "start", "FinishedAt": "end"},
            "RestartCount": 2, "NetworkSettings": {"Networks": {}}
        }]))
        with mock.patch.object(monitor.subprocess, "run", return_value=response) as fake_run:
            result = monitor.inspect_container("owls_container")
        self.assertEqual(fake_run.call_args.args[0], ["docker", "inspect", "owls_container"])
        self.assertEqual(result["status"], "exited")
        self.assertEqual(result["exit_code"], 137)
        self.assertTrue(result["oom_killed"])
        self.assertEqual(result["restart_count"], 2)
        self.assertEqual(result["finished_at"], "end")

    def test_terminal_status_messages_change_only(self):
        events = monitor.monitor_status_events(None, "owgw_diagnostics_approx", None, "ok")
        self.assertEqual(events, [])
        events = monitor.monitor_status_events(
            "owgw_diagnostics_approx", "owgw_diagnostics_approx", "ok", "ok")
        self.assertEqual(events, [])
        events = monitor.monitor_status_events(
            "owgw_diagnostics_approx", "tcp_established_approx", "ok", "HTTP_503")
        self.assertEqual(len(events), 2)
        self.assertIn("AP count source changed", events[0])
        self.assertIn("HTTP_503", events[1])
        events = monitor.monitor_status_events(
            "tcp_established_approx", "owgw_diagnostics_approx", "HTTP_503", "ok")
        self.assertEqual(len(events), 2)
        self.assertIn("recovered", events[1])
        self.assertEqual(monitor.monitor_status_events(
            None, "tcp_established_approx", None, "disabled"), [])
        self.assertEqual(monitor.monitor_status_events(
            None, "tcp_established_approx", None, "HTTP_401"),
            ["WARNING: diagnostics status: HTTP_401"])

    def test_fd_is_visible_in_periodic_console_line(self):
        # The console should expose file descriptor growth during 50K AP loads.
        import inspect
        source = inspect.getsource(monitor.main)
        self.assertIn('"cpu={}% fd={} APs={}', source)
        self.assertIn('fmt(available), fmt(cpu), fmt(fds),', source)
        self.assertIn('"fds"', monitor.output_fields())

    def test_read_only_monitor_cli(self):
        options = monitor.parser().parse_args(["--simulator-container", "owls_container",
                                                "--simulator-inspect-every", "30"])
        self.assertEqual(options.simulator_container, "owls_container")
        self.assertEqual(options.simulator_inspect_every, 30)


if __name__ == "__main__":
    unittest.main()
