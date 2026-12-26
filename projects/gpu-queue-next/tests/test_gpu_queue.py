"""Runs gpu-queue against the systemd user manager of the caller, with a fake GPU and a queue per test.

    GPU_QUEUE=/path/to/gpu-queue python3 tests/test_gpu_queue.py [TEST...]
"""

import fcntl
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

GPU_QUEUE = os.environ["GPU_QUEUE"]
RUNTIME = Path(os.environ["XDG_RUNTIME_DIR"])
BASH = shutil.which("bash")
MIB = 1024 * 1024
UNAVAILABLE = 75
FAILED = 125


def until(condition, seconds=30):
    end = time.monotonic() + seconds
    while not (value := condition()):
        if time.monotonic() > end:
            raise AssertionError("the condition did not become true")
        time.sleep(0.02)
    return value


class Queue(unittest.TestCase):
    def setUp(self):
        # The state goes to a runtime directory of the test; the user manager is the real one.
        self.root = Path(tempfile.mkdtemp(prefix="gpu-queue-test-", dir=RUNTIME))
        self.addCleanup(shutil.rmtree, self.root)
        for name in ["systemd", "bus"]:
            (self.root / name).symlink_to(RUNTIME / name)
        self.env = {**os.environ, "XDG_RUNTIME_DIR": str(self.root)}
        self.device = self.root / "gpu"
        self.device.mkdir()
        self.vram(used=0)
        # The arguments of a call are a script and its arguments.
        self.sh = {"command": [BASH, "-c"], "requiredVramMiB": 0}
        self.config = self.declare({"sh": self.sh})
        self.addCleanup(self.stop_all)

    def stop_all(self):
        # In this order, no other call starts in between.
        for number in sorted(self.status(), reverse=True):
            self.command("cancel", str(number))

    def vram(self, used, total=8000):
        for name, value in [("used", used), ("total", total)]:
            new = self.device / "new"
            new.write_text(f"{value * MIB}\n")
            new.rename(self.device / f"mem_info_vram_{name}")

    def declare(self, tasks, providers={}, name="config.json"):
        path = self.root / name
        declarations = {"device": str(self.device), "tasks": tasks, "providers": providers}
        path.write_text(json.dumps(declarations))
        return path

    def argv(self, *args, config=None):
        return [GPU_QUEUE, "--config", config or self.config, *args]

    def command(self, *args, **options):
        options = {"env": self.env, "capture_output": True, "timeout": 60, **options}
        return subprocess.run(self.argv(*args), **options)

    def start(self, *args, config=None, **options):
        """Starts a call and returns when it is in the queue, with its number."""
        before = set(self.status())
        quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
        options = {"env": self.env, **quiet, **options}
        process = subprocess.Popen(self.argv(*args, config=config), **options)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        process.number = until(lambda: max(set(self.status()) - before, default=None))
        return process

    def status(self):
        lines = self.command("status", check=True, text=True).stdout.splitlines()
        tickets = [line.split("  ", 2) for line in lines[1:]]
        return {int(number): (task, state) for number, task, state in tickets}

    def state(self, process):
        return self.status().get(process.number, ("", "gone"))[1]

    def hold(self):
        """A running task that ends when the returned file exists."""
        end = self.root / "end"
        holder = self.start("run", "sh", 'until [ -e "$0" ]; do sleep 0.05; done', end)
        until(lambda: self.state(holder) == "running")
        return holder, end

    def script(self, name, text):
        path = self.root / name
        path.write_text(f"#!{BASH}\n{text}\n")
        path.chmod(0o755)
        return [str(path)]

    # The task sees the call as if gpu-queue were not there.

    def test_task_gets_the_arguments_streams_directory_and_environment(self):
        args = [b"", b"a b", b"$HOME", b"%h", b"--help", b"new\nline", b"\xff\xfe", b"--"]
        show = 'printf "%s\\0" "$@"; pwd; cat; echo error >&2; exit 42'
        done = self.command("run", "sh", show, "name", *args, input=b"input", cwd=self.device)
        expected = b"\0".join(args) + b"\0" + bytes(self.device) + b"\ninput"
        self.assertEqual((done.returncode, done.stdout, done.stderr), (42, expected, b"error\n"))

        self.config = self.declare({"env": {**self.sh, "command": [shutil.which("env"), "-0"]}})
        for invocation in [{}, {"INVOCATION_ID": "of the caller"}]:
            env = {name: value for name, value in self.env.items() if name != "INVOCATION_ID"}
            env |= invocation | {"EMPTY": "", "LINES": "a\nb"}
            shown = self.command("run", "env", env=env, text=True).stdout.split("\0")[:-1]
            self.assertEqual(sorted(shown), sorted(f"{name}={env[name]}" for name in env))

    def test_task_keeps_the_process_and_its_signals(self):
        process = self.start("run", "sh", "trap 'exit 7' USR1; echo $$; while :; do sleep 0.05; done",
                             stdout=subprocess.PIPE)
        self.assertEqual(int(process.stdout.readline()), process.pid)
        process.send_signal(signal.SIGUSR1)
        self.assertEqual(process.wait(30), 7)
        self.assertEqual(self.command("run", "sh", "kill -KILL $$").returncode, -signal.SIGKILL)

    # The queue

    def test_calls_of_all_generations_run_one_at_a_time_in_order(self):
        holder, end = self.hold()
        other = self.declare({"other": self.sh}, name="next-generation.json")
        log = self.root / "log"
        script = 'mkdir "$0.busy" || echo overlap >> "$0"; echo $1 >> "$0"; sleep 0.1; rmdir "$0.busy"'
        calls = [
            self.start("run", "other", script, log, str(index), config=other)
            if index % 2
            else self.start("run", "sh", script, log, str(index))
            for index in range(6)
        ]
        numbers = [holder.number, *(call.number for call in calls)]
        self.assertEqual(numbers, sorted(set(numbers)))
        self.assertFalse(log.exists())
        end.touch()
        self.assertEqual([call.wait(60) for call in calls], [0] * 6)
        self.assertEqual(log.read_text().split(), [str(index) for index in range(6)])
        self.assertGreater(self.start("run", "sh", "sleep 1").number, calls[-1].number)

    def test_simultaneous_calls_never_overlap(self):
        log = self.root / "log"
        script = 'mkdir "$0.busy" || exit 9; echo >> "$0"; sleep 0.05; rmdir "$0.busy"'
        calls = [
            subprocess.Popen(self.argv(mode, "sh", script, log), env=self.env, stderr=subprocess.DEVNULL)
            for mode in ["run", "try"] * 6
        ]
        codes = [call.wait(60) for call in calls]
        self.assertEqual(codes[::2], [0] * 6)
        self.assertLessEqual(set(codes[1::2]), {0, UNAVAILABLE})
        self.assertEqual(len(log.read_text().splitlines()), codes.count(0))

    def test_only_try_gives_up_when_another_call_holds_the_lock(self):
        # The probe of `probed` lets the test take the lock between the probe and the start of the task.
        probing, answer, started = (self.root / name for name in ["probing", "answer", "started"])
        probe = self.script("probe", f"touch {probing}; until [ -e {answer} ]; do sleep 0.05; done; echo 0")
        self.config = self.declare({"sh": self.sh, "probed": {**self.sh, "requiredVramMiB": probe}})
        call = lambda *args: subprocess.Popen(self.argv(*args), env=self.env, stderr=subprocess.DEVNULL)
        probed = call("try", "probed", 'touch "$0"', started)
        until(probing.exists)
        with (self.root / "gpu-queue/lock").open() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            answer.touch()
            self.assertEqual(probed.wait(10), UNAVAILABLE)
            self.assertEqual(self.status(), {})
            waiting = call("run", "sh", "exit 3")
            self.assertEqual(self.command("try", "sh", "exit 4", timeout=10).returncode, UNAVAILABLE)
            self.assertIsNone(waiting.poll())
        self.assertEqual(waiting.wait(30), 3)
        self.assertFalse(started.exists())

    def test_ticket_lives_as_long_as_any_process_of_the_task(self):
        end = self.root / "end"
        script = 'setsid bash -c "until [ -e $0 ]; do sleep 0.05; done" & wait'
        first = self.start("run", "sh", script, end)
        until(lambda: self.state(first) == "running")
        second = self.start("run", "sh", "exit 3")
        first.kill()
        first.wait()
        time.sleep(1.5)
        self.assertEqual(self.state(second), f"waiting for ticket {first.number}")
        self.assertEqual(self.command("try", "sh", "exit 3").returncode, UNAVAILABLE)
        end.touch()
        self.assertEqual(second.wait(30), 3)

    def test_killed_waiter_leaves_the_queue(self):
        holder, end = self.hold()
        killed = self.start("run", "sh", 'touch "$0"', self.root / "started")
        last = self.start("run", "sh", "exit 3")
        killed.kill()
        killed.wait()
        self.assertEqual(sorted(self.status()), [holder.number, last.number])
        end.touch()
        self.assertEqual(last.wait(30), 3)
        self.assertFalse((self.root / "started").exists())

    def test_ticket_with_an_unknown_state_blocks(self):
        holder, end = self.hold()
        waiter = self.start("run", "sh", "exit 3")
        cgroup = Path(f"/proc/{holder.pid}/cgroup").read_text().strip().removeprefix("0::")
        events = Path(f"/sys/fs/cgroup{cgroup}/cgroup.events")
        events.chmod(0)
        until(lambda: "may still run" in self.state(waiter))
        self.assertIn("may still run", self.state(holder))
        self.assertEqual(self.command("try", "sh", "exit 3").returncode, UNAVAILABLE)
        events.chmod(0o444)
        until(lambda: self.state(waiter) == f"waiting for ticket {holder.number}")
        end.touch()
        self.assertEqual(waiter.wait(30), 3)

    def test_use_of_the_queue_from_inside_is_refused(self):
        inner = ' '.join(f"'{arg}'" for arg in self.argv("run", "sh", "exit 3"))
        scope = "systemd-run --user --scope --quiet"
        for prefix in ["", "env -i ", f"{scope} "]:
            # The task waits for the inner call instead of being replaced by it.
            done = self.command("run", "sh", f"{prefix}{inner}; exit $?", text=True)
            self.assertEqual(done.returncode, FAILED, done.stderr)
            self.assertIn("must not use the queue", done.stderr)
        probe = self.script("probe", f"{inner} 2>> {self.root}/inner; echo 0")
        self.config = self.declare({"sh": self.sh, "probed": {**self.sh, "requiredVramMiB": probe}})
        self.assertEqual(self.command("run", "probed", "exit 4").returncode, 4)
        self.assertIn("must not use the queue", (self.root / "inner").read_text())

    def test_only_registered_tasks_run(self):
        self.assertEqual(self.command("run", "missing").returncode, FAILED)
        self.assertEqual(self.command("try", "missing").returncode, FAILED)

    def test_call_without_a_runtime_directory_fails_as_gpu_queue(self):
        env = {name: value for name, value in self.env.items() if name != "XDG_RUNTIME_DIR"}
        self.assertEqual(self.command("run", "sh", "exit 3", env=env).returncode, FAILED)

    # Cancellation

    def test_cancel_stops_everything_of_one_ticket(self):
        script = 'setsid sleep 1000 & echo $!; wait'
        running = self.start("run", "sh", script, stdout=subprocess.PIPE)
        descendant = Path("/proc", running.stdout.readline().decode().strip())
        waiting = self.start("run", "sh", 'touch "$0"', self.root / "started")
        last = self.start("run", "sh", "exit 3")
        self.assertEqual(self.command("cancel", str(waiting.number)).returncode, 0)
        # The signal and the check of the waiter itself race.
        self.assertIn(waiting.wait(30), [-signal.SIGTERM, FAILED])
        self.assertEqual(sorted(self.status()), [running.number, last.number])
        self.assertTrue(descendant.exists())
        self.assertEqual(self.command("cancel", str(running.number)).returncode, 0)
        self.assertFalse(descendant.exists())
        self.assertEqual(last.wait(30), 3)
        self.assertFalse((self.root / "started").exists())
        for number in [running.number, last.number, 1000]:
            self.assertEqual(self.command("cancel", str(number)).returncode, FAILED)

    def test_cancelled_call_starts_nothing_even_if_it_ignores_the_signal(self):
        started = self.root / "started"
        end = self.root / "end"
        probe = self.script("probe", f"until [ -e {end} ]; do sleep 0.05; done; echo 0")
        self.config = self.declare({"probed": {**self.sh, "requiredVramMiB": probe}})
        ignore = lambda: signal.signal(signal.SIGTERM, signal.SIG_IGN)
        call = lambda: self.start("run", "probed", 'touch "$0"', started, preexec_fn=ignore)
        probing, waiting = call(), call()
        for ticket in [waiting, probing]:
            cancel = subprocess.Popen(self.argv("cancel", str(ticket.number)), env=self.env)
            self.addCleanup(cancel.wait)
            until(lambda: self.state(ticket) in ["being cancelled", "gone"])
        # The probe holds the first call, and the second one does not wait for its turn to stop.
        self.assertEqual(waiting.wait(5), FAILED)
        end.touch()
        self.assertEqual(probing.wait(30), FAILED)
        self.assertFalse(started.exists())

    # VRAM

    def test_try_neither_waits_nor_releases(self):
        release = self.script("release", f"touch {self.root}/released")
        self.config = self.declare({"big": {**self.sh, "requiredVramMiB": 4000}, "sh": self.sh},
                                   {"other": {"release": release}})
        self.assertEqual(self.command("try", "big", "exit 3").returncode, 3)
        self.vram(used=5000)
        self.assertEqual(self.command("try", "big", "exit 3").returncode, UNAVAILABLE)
        self.vram(used=0)
        holder, end = self.hold()
        self.assertEqual(self.command("try", "big", "exit 3").returncode, UNAVAILABLE)
        self.assertEqual(list(self.status()), [holder.number])
        self.assertFalse((self.root / "released").exists())

    def test_other_providers_release_in_turn_until_the_task_fits(self):
        log = self.root / "log"
        used = self.device / "mem_info_vram_used"
        providers = {
            "a": {"release": self.script("a", f"echo a >> {log}; echo noise; exit 1")},
            "b": {"release": self.script("b", f"echo b >> {log}; "
                                         f"[ $(grep -c b {log}) = 1 ] || echo {1000 * MIB} > {used}")},
            "own": {"release": self.script("own", f"echo own >> {log}")},
        }
        task = {**self.sh, "requiredVramMiB": 4000, "provider": "own"}
        self.config = self.declare({"big": task}, providers)
        self.vram(used=5000)
        call = self.start("run", "big", "echo output", stdout=subprocess.PIPE)
        until(lambda: self.state(call) == "waiting for 4000 MiB of free VRAM; "
                                          "the release of a failed (exit status: 1)")
        self.assertEqual(call.communicate(timeout=30)[0], b"output\n")
        self.assertEqual(log.read_text().split(), ["a", "b", "a", "b"])

    def test_probe_decides_the_amount(self):
        answer = self.root / "answer"
        probe = self.script("probe", f"cat {answer}")
        released = self.root / "released"
        self.config = self.declare({"probed": {**self.sh, "requiredVramMiB": probe}},
                                   {"other": {"release": self.script("release", f"touch {released}")}})
        self.vram(used=5000)
        zeros = "0" * 60
        for text, code in [("3000\n", 3), ("0", 3), ("3001\n", UNAVAILABLE), ("8001\n", FAILED),
                           ("", FAILED), ("-1\n", FAILED), ("3000 MiB\n", FAILED), ("1\n1\n", FAILED),
                           # An answer has at most 64 bytes. The start of a longer one means nothing.
                           (zeros + "300\n", 3), (zeros + "3000\n", FAILED), (zeros + "40000\n", FAILED)]:
            answer.write_text(text)
            self.assertEqual(self.command("try", "probed", "exit 3").returncode, code, text)
            if code != UNAVAILABLE:
                self.assertEqual(self.command("run", "probed", "exit 3").returncode, code, text)
        self.assertFalse(released.exists())

    def test_unknown_amounts_wait_without_a_release(self):
        released = self.root / "released"
        answer = self.root / "answer"
        probe = self.script("probe", f"cat {answer}")
        self.config = self.declare({"probed": {**self.sh, "requiredVramMiB": probe}},
                                   {"other": {"release": self.script("release", f"touch {released}")}})
        self.assertEqual(self.command("try", "probed", "exit 3").returncode, UNAVAILABLE)
        call = self.start("run", "probed", "exit 3")
        until(lambda: self.state(call) == "waiting: the VRAM probe failed (exit status: 1)")
        self.device.rename(self.root / "unplugged")
        answer.write_text("3000")
        until(lambda: "waiting: cannot read" in self.state(call))
        (self.root / "unplugged").rename(self.device)
        self.assertEqual(call.wait(30), 3)
        self.assertFalse(released.exists())

    def test_hanging_helper_is_killed_with_its_descendants(self):
        pids = self.root / "pids"
        probe = self.script("probe", f"setsid sleep 1000 & echo $! $$ > {pids}; exec sleep 1000")
        self.config = self.declare({"probed": {**self.sh, "requiredVramMiB": probe}})
        self.assertEqual(self.command("try", "probed", "exit 3").returncode, UNAVAILABLE)
        for pid in pids.read_text().split():
            self.assertFalse(Path("/proc", pid).exists())
        self.assertEqual(self.status(), {})

    def test_status_hides_the_arguments(self):
        call = self.start("run", "sh", "sleep 1000", "secret")
        until(lambda: self.state(call) == "running")
        unit = Path(f"/proc/{call.pid}/cgroup").read_text().strip().rsplit("/")[-1]
        shown = self.command("status", text=True).stdout
        self.assertEqual(shown, f"VRAM: 8000 MiB free of 8000 MiB\n{call.number}  sh  running\n")
        properties = subprocess.run(["systemctl", "--user", "show", unit], capture_output=True, text=True)
        self.assertNotIn("secret", properties.stdout)
        for file in (self.root / "gpu-queue").iterdir():
            self.assertNotIn("secret", file.read_text())


def main():
    loader = unittest.defaultTestLoader
    suite = loader.loadTestsFromNames(sys.argv[1:] or ["Queue"], sys.modules[__name__])
    tests = [test for part in suite for test in (part if isinstance(part, unittest.TestSuite) else [part])]

    def run(test):
        start = time.monotonic()
        result = unittest.TestResult()
        test.run(result)
        problems = [text for _, text in result.failures + result.errors]
        print("FAIL" if problems else "ok", f"{time.monotonic() - start:5.1f}s", test.id(), flush=True)
        return problems

    # The tests wait most of the time, and each has its own queue.
    with ThreadPoolExecutor(8) as pool:
        problems = sum(pool.map(run, tests), [])
    print(*problems, f"{len(tests)} tests, {len(problems)} problems", sep="\n")
    sys.exit(bool(problems) or not tests)


if __name__ == "__main__":
    main()
