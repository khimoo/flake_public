"""The hook of plamo-translate with its task on the GPU, whose server is llama_server.py.

    plamo.py HOOK GPU_PORT CPU_PORT
"""

import json
import os
from pathlib import Path
import subprocess
import sys
import time
import unittest

from machine import QueueTest, calls, connects, until

HOOK = sys.argv.pop(1)
GPU_PORT, CPU_PORT = int(sys.argv.pop(1)), int(sys.argv.pop(1))


class Plamo(QueueTest):
    def setUp(self):
        super().setUp()
        cpu = subprocess.Popen([sys.executable, "-B", Path(__file__).with_name("llama_server.py"), str(CPU_PORT), "CPUで訳しました。"],
                               stderr=subprocess.DEVNULL)
        self.addCleanup(cpu.wait)
        self.addCleanup(cpu.kill)
        until(lambda: connects(CPU_PORT))

    def show(self):
        """Return a hook that translates a reply."""
        env = os.environ | {"CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_PID": str(os.getpid())}
        hook = subprocess.Popen([HOOK], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.addCleanup(hook.wait)
        self.addCleanup(hook.kill)
        json.dump({"hook_event_name": "MessageDisplay", "session_id": str(hook.pid), "message_id": "message",
                   "index": 0, "final": True, "delta": "Here is the answer."}, hook.stdin)
        hook.stdin.close()
        hook.stdin = None
        return hook

    def shown(self, hook):
        output, _ = hook.communicate(timeout=30)
        return json.loads(output)["hookSpecificOutput"]["displayContent"]

    def assertGpuFree(self):
        self.assertEqual(calls(), [])
        self.assertFalse(connects(GPU_PORT))

    def test_translation_on_the_gpu_leaves_nothing_there(self):
        self.assertEqual(self.shown(self.show()), "GPUで訳しました。")
        self.assertGpuFree()

    def test_cpu_translates_while_another_task_has_the_gpu(self):
        self.hold_gpu()
        self.assertEqual(self.shown(self.show()), "CPUで訳しました。")
        self.assertEqual(len(calls()), 1)

    def test_second_translation_does_not_wait_for_the_first(self):
        go_on = self.hold("translation")
        first = self.show()
        until(lambda: connects(GPU_PORT))
        second = self.show()
        time.sleep(1)
        go_on()
        self.assertEqual([self.shown(first), self.shown(second)], ["GPUで訳しました。", "CPUで訳しました。"])

    def test_cpu_translates_when_the_server_cannot_start(self):
        self.hold("start")
        started = time.monotonic()
        self.assertEqual(self.shown(self.show()), "CPUで訳しました。")
        self.assertLess(time.monotonic() - started, 10)
        self.assertGpuFree()

    def test_killed_translation_frees_the_gpu(self):
        self.hold("translation")
        hook = self.show()
        until(lambda: connects(GPU_PORT))
        hook.kill()
        until(lambda: not calls())
        self.assertGpuFree()


if __name__ == "__main__":
    unittest.main()
