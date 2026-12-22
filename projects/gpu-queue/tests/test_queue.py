import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import unittest

PROJECT = Path(__file__).resolve().parents[1]
PYTHON = sys.executable
SERVER = """
import os, time
from pathlib import Path
with open("servers", "a") as log:
    print(os.getpid(), file=log)
time.sleep(30)
"""
DAEMON = """
from pathlib import Path
import sys
import gpu_queue
def active():
    import time
    if Path("pause").exists():
        Path("entered").touch()
        while Path("pause").exists():
            time.sleep(0.005)
    return Path("game").exists()
def release():
    return not Path("resident").exists()
gpu_queue.serve([sys.executable, '-c', sys.argv[1]], active, release, idle=1, turns=b'\\0' + sys.argv[2].encode())
"""


def until(predicate):
    end = time.monotonic() + 5
    while not predicate():
        if time.monotonic() > end:
            raise AssertionError(predicate)
        time.sleep(0.01)


class QueueTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.path = self.root / "gpu-queue.sock"
        self.servers = self.root / "servers"
        self.turns = f"\0gpu-queue-turn-{self.root}"
        self.daemon = self.spawn(DAEMON, SERVER, self.turns[1:])
        until(self.path.exists)

    def spawn(self, code, *args):
        child = subprocess.Popen([PYTHON, "-c", code, *args], cwd=self.root,
                                 env=dict(os.environ, XDG_RUNTIME_DIR=str(self.root), PYTHONPATH=str(PROJECT)))
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        return child

    def batch(self, code):
        return self.spawn("import gpu_queue, sys; sys.exit(gpu_queue.run(sys.argv[1:], True))",
                          PYTHON, "-c", code)

    def request(self):
        client = socket.socket(socket.AF_UNIX)
        self.addCleanup(client.close)
        client.connect(str(self.path))
        client.settimeout(5)
        client.sendall(b"lease\n")
        return client

    def turn(self):
        client = socket.socket(socket.AF_UNIX)
        self.addCleanup(client.close)
        client.connect(self.turns)
        client.settimeout(5)
        return client

    def finish(self, client):
        client.sendall(b"done\n")
        client.close()

    def test_fifo_reentry_and_warm_reuse(self):
        first = self.request()
        self.assertEqual(first.recv(6), b"ready\n")
        until(self.servers.exists)
        waiter = self.request()
        self.finish(first)
        late = self.request()
        self.assertEqual(waiter.recv(6), b"ready\n")
        self.finish(waiter)
        self.assertEqual(late.recv(6), b"ready\n")
        self.finish(late)
        pid, = self.servers.read_text().splitlines()
        until(lambda: not Path(f"/proc/{pid}").exists())

    def test_batch_displaces_idle_server(self):
        client = self.request()
        self.assertEqual(client.recv(6), b"ready\n")
        until(self.servers.exists)
        pid = self.servers.read_text().strip()
        child = self.batch(f"import os; assert not os.path.exists('/proc/{pid}')")
        self.finish(client)
        self.assertEqual(child.wait(timeout=4), 0)

    def test_dead_client_releases_batch_and_fds(self):
        child = self.batch("import time, os; open('pid','w').write(str(os.getpid())); time.sleep(60)")
        until(lambda: (self.root / "pid").exists() and (self.root / "pid").read_text())
        pid = (self.root / "pid").read_text()
        child.kill()
        self.assertEqual(self.batch(f"import os; assert not os.path.exists('/proc/{pid}')").wait(5), 0)

    def test_inhibit_and_resume(self):
        child = self.batch("""
import signal, time
from pathlib import Path
if not Path('term').exists():
    def stop(*args):
        Path('term').touch()
        raise SystemExit
    signal.signal(signal.SIGTERM, stop)
    Path('running').touch()
    time.sleep(30)
assert not Path('game').exists()
""")
        until((self.root / "running").exists)
        start = time.monotonic()
        game = self.root / "game"
        game.touch()
        until((self.root / "term").exists)
        self.assertLess(time.monotonic() - start, 1)
        time.sleep(0.35)
        self.assertIsNone(child.poll())
        game.unlink()
        self.assertEqual(child.wait(5), 0)

    def test_abandoned_translation_restarts_server(self):
        client = self.request()
        self.assertEqual(client.recv(6), b"ready\n")
        until(self.servers.exists)
        client.close()
        next_client = self.request()
        self.assertEqual(next_client.recv(6), b"ready\n")
        until(lambda: len(self.servers.read_text().splitlines()) == 2)
        self.finish(next_client)
        until(lambda: all(not Path("/proc", p).exists() for p in self.servers.read_text().splitlines()))

    def test_detached_grandchild_cannot_outlive_turn(self):
        first = self.batch("""
import subprocess, sys
child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)"], start_new_session=True)
with open("orphan", "w") as log:
    print(child.pid, file=log)
""")
        self.assertEqual(first.wait(5), 0)
        pid = int((self.root / "orphan").read_text())
        self.assertEqual(self.batch(f"import os; assert not os.path.exists('/proc/{pid}')").wait(5), 0)

    def test_cancelled_waiters_do_not_exhaust_file_descriptors(self):
        holder = self.request()
        self.assertEqual(holder.recv(6), b"ready\n")
        first = self.request()
        for _ in range(1030):
            self.request().close()
        last = self.request()
        self.finish(holder)
        self.assertEqual(first.recv(6), b"ready\n")
        self.finish(first)
        self.assertEqual(last.recv(6), b"ready\n")
        self.finish(last)

    def test_disconnect_while_granting_lease(self):
        pause = self.root / "pause"
        pause.touch()
        client = self.request()
        until((self.root / "entered").exists)
        client.close()
        pause.unlink()
        self.assertEqual(self.batch("pass").wait(5), 0)

    def test_job_waits_until_resident_releases_gpu(self):
        resident = self.root / "resident"
        resident.touch()
        child = self.batch("import os; assert not os.path.exists('resident')")
        time.sleep(0.5)
        self.assertIsNone(child.poll())
        resident.unlink()
        self.assertEqual(child.wait(5), 0)

    def test_lease_client_can_leave_while_resident_holds_gpu(self):
        resident = self.root / "resident"
        resident.touch()
        client = self.request()
        client.settimeout(0.5)
        with self.assertRaises(TimeoutError):
            client.recv(6)
        client.close()
        resident.unlink()
        self.assertEqual(self.batch("pass").wait(5), 0)
        self.assertFalse(self.servers.exists())

    def test_turn_follows_running_job_and_precedes_waiting_job(self):
        running = self.batch("""
from pathlib import Path
import time
Path("running").touch()
while not Path("finish").exists():
    time.sleep(0.01)
""")
        until((self.root / "running").exists)
        waiting = self.batch("import os; assert os.path.exists('loaded') and not os.path.exists('resident')")
        turn = self.turn()
        turn.settimeout(0.5)
        with self.assertRaises(TimeoutError):
            turn.recv(6)
        turn.settimeout(5)
        (self.root / "finish").touch()
        self.assertEqual(turn.recv(6), b"ready\n")
        turn.close()
        self.assertEqual(running.wait(5), 0)
        # The resident is still loading, so the next job must not start.
        time.sleep(0.5)
        self.assertIsNone(waiting.poll())
        resident = self.root / "resident"
        resident.touch()
        (self.root / "loaded").touch()
        time.sleep(1.5)
        self.assertIsNone(waiting.poll())
        resident.unlink()
        self.assertEqual(waiting.wait(5), 0)

    def test_turn_passes_job_that_waits_for_game(self):
        game = self.root / "game"
        game.touch()
        child = self.batch("pass")
        time.sleep(0.3)
        turn = self.turn()
        self.assertEqual(turn.recv(6), b"ready\n")
        (self.root / "resident").touch()
        self.assertIsNone(child.poll())

    def test_turn_displaces_idle_server(self):
        client = self.request()
        self.assertEqual(client.recv(6), b"ready\n")
        until(self.servers.exists)
        pid = self.servers.read_text().strip()
        turn = self.turn()
        self.finish(client)
        self.assertEqual(turn.recv(6), b"ready\n")
        self.assertFalse(Path("/proc", pid).exists())

    def test_finished_job_is_not_restarted_after_game(self):
        child = self.batch("""
from pathlib import Path
import os, time
with open("runs", "a") as runs:
    print(os.getpid(), file=runs)
while not Path("finish").exists():
    time.sleep(0.01)
""")
        runs = self.root / "runs"
        until(lambda: runs.exists() and runs.read_text())
        pid = int(runs.read_text())
        pause = self.root / "pause"
        pause.touch()
        until((self.root / "entered").exists)
        (self.root / "finish").touch()
        until(lambda: Path(f"/proc/{pid}/stat").read_text().split()[2] == "Z")
        game = self.root / "game"
        game.touch()
        pause.unlink()
        until(lambda: not Path(f"/proc/{pid}").exists())
        game.unlink()
        self.assertEqual(child.wait(5), 0)
        self.assertEqual(runs.read_text().splitlines(), [str(pid)])
