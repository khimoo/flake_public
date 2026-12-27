"""What the tests of this directory share: the queue and the fake GPU users of the machine in ../default.nix.

The task `batch` runs a script. While /run/fake/hold-NAME exists, the fake that knows NAME waits.
"""

from pathlib import Path
import socket
import subprocess
import time
import unittest

FAKE = Path("/run/fake")


def until(condition, seconds=20):
    end = time.monotonic() + seconds
    while not (value := condition()):
        if time.monotonic() > end:
            raise AssertionError("the condition did not become true; events: " + (FAKE / "events").read_text())
        time.sleep(0.02)
    return value


def run(*argv):
    return subprocess.run(argv, capture_output=True, text=True, timeout=60)


def calls():
    """The numbers of the calls in the queue."""
    return [int(line.split()[0]) for line in run("gpu-queue", "status").stdout.splitlines()[1:]]


def connects(port):
    with socket.socket() as client:
        return client.connect_ex(("127.0.0.1", port)) == 0


class QueueTest(unittest.TestCase):
    def setUp(self):
        self.addCleanup(self.reset)
        self.reset()

    def reset(self):
        for hold in FAKE.glob("hold-*"):
            hold.unlink()
        for number in reversed(calls()):
            run("gpu-queue", "cancel", str(number))

    def hold(self, name):
        """Return what ends the wait."""
        (FAKE / f"hold-{name}").touch()
        return (FAKE / f"hold-{name}").unlink

    def batch(self, script="echo batch >>/run/fake/events"):
        before = calls()
        process = subprocess.Popen(["gpu-queue", "run", "batch", script], stderr=subprocess.DEVNULL)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        until(lambda: process.poll() is not None or set(calls()) - set(before))
        return process

    def hold_gpu(self):
        """Return what lets the GPU go again."""
        self.batch("touch /run/fake/hold-batch; while [ -e /run/fake/hold-batch ]; do sleep 0.02; done")
        until((FAKE / "hold-batch").exists)
        return (FAKE / "hold-batch").unlink
