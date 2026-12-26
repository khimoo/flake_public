"""Calls of services and of other callers on the machine of gpu-queue-next-home. The task `sh` runs a script."""

from pathlib import Path
import subprocess
import tempfile
import time
import unittest

BUSY = Path("/run/gpu/busy")


def until(condition, seconds=30):
    end = time.monotonic() + seconds
    while not (value := condition()):
        if time.monotonic() > end:
            raise AssertionError("the condition did not become true")
        time.sleep(0.05)
    return value


def systemctl(*args):
    return subprocess.run(["systemctl", "--user", *args], capture_output=True, text=True, timeout=60)


def calls():
    """The numbers of the calls in the queue."""
    status = subprocess.run(["gpu-queue", "status"], check=True, capture_output=True, text=True).stdout
    return [int(line.split()[0]) for line in status.splitlines()[1:]]


class Calls(unittest.TestCase):
    def setUp(self):
        self.done = Path(self.enterContext(tempfile.TemporaryDirectory())) / "done"
        self.addCleanup(lambda: [subprocess.run(["gpu-queue", "cancel", str(number)]) for number in reversed(calls())])
        self.addCleanup(systemctl, "stop", "caller")

    def call(self, script):
        """Return the number of a call that this service did not make."""
        before = calls()
        process = subprocess.Popen(["gpu-queue", "run", "sh", script], stderr=subprocess.DEVNULL)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        return until(lambda: set(calls()) - set(before)).pop()

    def start_service(self):
        before = calls()
        self.assertEqual(systemctl("start", "caller").returncode, 0)
        return until(lambda: set(calls()) - set(before)).pop()

    def test_guard_holds_every_task_back(self):
        BUSY.touch()
        self.addCleanup(BUSY.unlink, missing_ok=True)
        attempts = [["fits"], ["sh", "true"]]
        codes = [subprocess.run(["gpu-queue", "try", *attempt]).returncode for attempt in attempts]
        self.assertEqual(codes, [75, 75])
        BUSY.unlink()
        codes = [subprocess.run(["gpu-queue", "try", *attempt]).returncode for attempt in attempts]
        self.assertEqual(codes, [0, 0])

    def test_stopped_service_leaves_no_running_call(self):
        self.start_service()
        other = self.call(f"touch {self.done}; sleep infinity")
        systemctl("stop", "caller")
        self.assertEqual(calls(), [other])
        until(self.done.exists)
        self.assertNotEqual(systemctl("is-failed", "caller").returncode, 0)

    def test_stopped_service_leaves_no_waiting_call(self):
        other = self.call("sleep infinity")
        self.start_service()
        systemctl("stop", "caller")
        self.assertEqual(calls(), [other])

    def test_call_that_cannot_be_read_fails_the_service_after_its_own_calls_stop(self):
        other = self.call("exec env -i sleep infinity")
        self.start_service()
        systemctl("stop", "caller")
        self.assertEqual(calls(), [other])
        self.assertEqual(systemctl("is-failed", "caller").returncode, 0)


if __name__ == "__main__":
    unittest.main()
