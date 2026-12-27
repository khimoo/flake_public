"""Regression tests for gpu_queue_stop_caller.py."""

import errno
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import gpu_queue_stop_caller as stop_caller


class StopCallerTests(unittest.TestCase):
    def test_enodev_and_vanished_cgroup_count_as_empty(self):
        with tempfile.TemporaryDirectory() as directory:
            live = Path(directory)
            missing = live / "gone"
            self.assertEqual(stop_caller.processes(missing), [])
            with mock.patch.object(Path, "read_text", side_effect=OSError(errno.ENODEV, "No such device")):
                self.assertEqual(stop_caller.processes(live), [])
            with mock.patch.object(Path, "read_text", side_effect=OSError(errno.ENOENT, "No such file")):
                self.assertEqual(stop_caller.processes(live), [])
            with mock.patch.object(Path, "read_text", side_effect=PermissionError(errno.EACCES, "denied")):
                with self.assertRaises(PermissionError):
                    stop_caller.processes(live)

    def test_exact_caller_marker_matching(self):
        caller = b"GPU_QUEUE_CALLER=caller.service"
        with mock.patch.object(stop_caller, "processes", return_value=["10", "20"]):
            with mock.patch.object(
                Path,
                "read_bytes",
                side_effect=[
                    b"GPU_QUEUE_CALLER=caller.service.extra\0OTHER=1\0",
                    b"PREFIX_GPU_QUEUE_CALLER=caller.service\0",
                ],
            ):
                self.assertFalse(stop_caller.called_by_service(Path("/fake"), caller))
            with mock.patch.object(
                Path,
                "read_bytes",
                side_effect=[b"A=1\0", b"A=1\0GPU_QUEUE_CALLER=caller.service\0"],
            ):
                self.assertTrue(stop_caller.called_by_service(Path("/fake"), caller))

    def test_rechecks_transient_unknown_after_slow_stop_and_stops_all_matches(self):
        now = [0.0]
        stopped = []
        checks = {"u_transient_other": 0, "u_transient_ours": 0}

        def fake_run(cmd, **kwargs):
            if "list-units" in cmd:
                units = "gpu-queue-a.scope loaded\ngpu-queue-b.scope loaded\ngpu-queue-c.scope loaded\n"
                return mock.Mock(stdout=units)
            if "show" in cmd:
                return mock.Mock(stdout=f"/{cmd[-1]}\n")
            if "stop" in cmd:
                stopped.append(cmd[cmd.index("stop") + 1 :])
                now[0] += 6.0
                return mock.Mock(returncode=0)
            raise AssertionError(cmd)

        def fake_called(scope, caller):
            if scope.name == "gpu-queue-a.scope":
                return True
            if scope.name == "gpu-queue-b.scope":
                checks["u_transient_other"] += 1
                return None if checks["u_transient_other"] == 1 else False
            if scope.name == "gpu-queue-c.scope":
                checks["u_transient_ours"] += 1
                return None if checks["u_transient_ours"] == 1 else True
            raise AssertionError(scope)

        with (
            mock.patch.dict("os.environ", {"GPU_QUEUE_CALLER": "caller.service"}),
            mock.patch.object(stop_caller.subprocess, "run", side_effect=fake_run),
            mock.patch.object(stop_caller, "called_by_service", side_effect=fake_called),
            mock.patch.object(stop_caller, "processes", return_value=[]),
            mock.patch.object(stop_caller.time, "monotonic", side_effect=lambda: now[0]),
            mock.patch.object(stop_caller.time, "sleep", side_effect=lambda s: now.__setitem__(0, now[0] + s)),
        ):
            with self.assertRaises(SystemExit) as exited:
                stop_caller.main()
        self.assertFalse(exited.exception.code)
        self.assertEqual(stopped, [["gpu-queue-a.scope"], ["gpu-queue-c.scope"]])
        self.assertEqual(checks, {"u_transient_other": 2, "u_transient_ours": 2})

    def test_genuinely_unreadable_live_call_fails_after_bounded_wait(self):
        now = [0.0]
        stopped = []
        stderr = io.StringIO()

        def fake_run(cmd, **kwargs):
            if "list-units" in cmd:
                return mock.Mock(stdout="gpu-queue-a.scope loaded\ngpu-queue-u.scope loaded\n")
            if "show" in cmd:
                return mock.Mock(stdout=f"/{cmd[-1]}\n")
            if "stop" in cmd:
                stopped.append(cmd[cmd.index("stop") + 1 :])
                now[0] += 6.0
                return mock.Mock(returncode=0)
            raise AssertionError(cmd)

        def fake_called(scope, caller):
            return True if scope.name == "gpu-queue-a.scope" else None

        with (
            mock.patch.dict("os.environ", {"GPU_QUEUE_CALLER": "caller.service"}),
            mock.patch.object(stop_caller.subprocess, "run", side_effect=fake_run),
            mock.patch.object(stop_caller, "called_by_service", side_effect=fake_called),
            mock.patch.object(stop_caller, "processes", return_value=[]),
            mock.patch.object(stop_caller.time, "monotonic", side_effect=lambda: now[0]),
            mock.patch.object(stop_caller.time, "sleep", side_effect=lambda s: now.__setitem__(0, now[0] + s)),
            mock.patch.object(sys, "stderr", stderr),
        ):
            with self.assertRaises(SystemExit) as exited:
                stop_caller.main()
        self.assertTrue(exited.exception.code)
        self.assertEqual(stopped, [["gpu-queue-a.scope"]])
        self.assertIn("gpu-queue-u.scope", stderr.getvalue())
        self.assertAlmostEqual(now[0], 11.0, delta=0.2)


if __name__ == "__main__":
    unittest.main()
