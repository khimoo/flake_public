"""Run the hook with two fake hooks in place of claudish and PLaMo.

Arguments: hook.py. What it imports is on PYTHONPATH.
"""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

HOOK = sys.argv.pop(1)
# Like claudish, it hides the parts of a streamed message until the last one. It waits while the file `gpu-busy` exists.
CLAUDISH = """
import json, os, sys, time
from pathlib import Path
event = json.load(sys.stdin)
home = Path(os.environ["HOME"])
if event["hook_event_name"] == "SessionStart":
    print(json.dumps({"systemMessage": "claudish"}))
    sys.exit()
parts = home / "parts"
if event["hook_event_name"] == "MessageDisplay":
    with parts.open("a") as file:
        file.write(event["delta"])
    if not event["final"]:
        print(json.dumps({"hookSpecificOutput": {"displayContent": ""}}))
        sys.exit()
(home / "waits").touch()
while (home / "gpu-busy").exists():
    time.sleep(0.02)
if event["hook_event_name"] == "PreToolUse":
    print(json.dumps({"hookSpecificOutput": {"updatedInput": {"message": "G"}}}))
elif not (home / "claudish-off").exists():
    print(json.dumps({"hookSpecificOutput": {"displayContent": "G:" + parts.read_text()}}))
parts.unlink(missing_ok=True)
"""
PLAMO = """
import json, os, sys
from pathlib import Path
event = json.load(sys.stdin)
if event["hook_event_name"] == "UserPromptSubmit":
    (Path(os.environ["HOME"]) / "said").write_text(event["prompt"])
elif event["hook_event_name"] == "PreToolUse":
    print(json.dumps({"hookSpecificOutput": {"updatedInput": {"message": "P"}}}))
else:
    print(json.dumps({"hookSpecificOutput": {"displayContent": "P:" + event["delta"]}}))
"""


class HookTests(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.chosen = self.home / ".claude" / "translator-plamo"
        self.chosen.parent.mkdir()
        self.env = {"PATH": os.environ["PATH"], "PYTHONPATH": os.environ["PYTHONPATH"], "HOME": str(self.home),
                    "XDG_RUNTIME_DIR": str(self.home)}
        for name, script in (("CLAUDISH_HOOK", CLAUDISH), ("PLAMO_HOOK", PLAMO)):
            path = self.home / name
            path.write_text(f"#!{sys.executable}\n{script}")
            path.chmod(0o755)
            self.env[name] = str(path)
        self.claude("cli")

    def claude(self, entrypoint, **started_with):
        """Run the next hooks as children of a Claude Code process that was started with these variables."""
        process = subprocess.Popen(["sleep", "600"], env={"PATH": os.environ["PATH"]} | started_with)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        self.env |= {"CLAUDE_CODE_ENTRYPOINT": entrypoint, "CLAUDE_PID": str(process.pid)}

    def start(self, **event):
        hook = subprocess.Popen([sys.executable, "-B", HOOK], env=self.env, text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.addCleanup(hook.wait)
        self.addCleanup(hook.kill)
        json.dump({"session_id": "session"} | event, hook.stdin)
        hook.stdin.close()
        hook.stdin = None
        return hook

    def finish(self, hook):
        output = hook.communicate(timeout=20)[0]
        self.assertEqual(hook.returncode, 0)
        return json.loads(output) if output else {}

    def part(self, delta, index=0, final=True, **event):
        return self.start(hook_event_name="MessageDisplay", message_id="message", index=index, final=final, delta=delta, **event)

    def shown(self, hook):
        return self.finish(hook).get("hookSpecificOutput", {}).get("displayContent")

    def show(self, *args, **event):
        return self.shown(self.part(*args, **event))

    def send(self):
        return self.start(hook_event_name="PreToolUse", tool_name="mcp__t3-code__send_to_user", tool_input={"message": "A draft."})

    def wait_for_claudish(self):
        deadline = time.monotonic() + 10
        while not (self.home / "waits").exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(0.02)

    def test_only_a_session_that_the_user_reads_is_changed(self):
        for name, entrypoint, started_with, changed in (
            ("terminal", "cli", {}, True),
            ("T3 Code", "t3-code", {}, True),
            ("Hermes", "hermes-agent", {}, True),
            ("claude -p", "sdk-cli", {}, False),
            ("claude -p in the shell of Claude", "t3-code", {"CLAUDECODE": "1"}, False),
        ):
            with self.subTest(name):
                self.claude(entrypoint, **started_with)
                self.assertEqual(self.show("Done."), "G:Done." if changed else None)
                self.assertEqual(self.finish(self.start(hook_event_name="SessionStart")) != {}, changed)

    def test_subagent_reply_stays(self):
        self.assertIsNone(self.show("Done.", agent_id="agent"))

    def test_session_starts_with_the_instructions_and_the_notice_of_the_translator_in_use(self):
        start = lambda: self.finish(self.start(hook_event_name="SessionStart"))
        self.assertEqual(start()["systemMessage"], "claudish")
        self.chosen.touch()
        self.assertIn("claude-translator gemma", start()["systemMessage"])
        self.assertIn("in English", start()["hookSpecificOutput"]["additionalContext"])

    def test_plamo_learns_what_the_user_says_while_gemma_is_in_use(self):
        self.assertEqual(self.finish(self.start(hook_event_name="UserPromptSubmit", prompt="Why?")), {})
        self.assertEqual((self.home / "said").read_text(), "Why?")

    def test_choosing_plamo_releases_a_reply_that_waits_for_the_gpu(self):
        (self.home / "gpu-busy").touch()
        self.assertEqual(self.show("One.\n", 0, False), "")
        waiting = self.part("Two.", 1, True)
        self.wait_for_claudish()
        self.chosen.touch()
        self.assertEqual(self.shown(waiting), "P:One.\nTwo.")
        self.assertEqual(self.show("Three."), "P:Three.")

    def test_choosing_plamo_releases_a_message_sent_during_the_work(self):
        (self.home / "gpu-busy").touch()
        waiting = self.send()
        self.wait_for_claudish()
        self.chosen.touch()
        self.assertEqual(self.finish(waiting)["hookSpecificOutput"]["updatedInput"], {"message": "P"})

    def test_choosing_plamo_during_a_streamed_reply_keeps_its_hidden_parts(self):
        self.assertEqual(self.show("One.\n", 0, False), "")
        self.chosen.touch()
        self.assertEqual([self.show("Two.\n", 1, False), self.show("Three.", 2, True)], ["P:One.\nTwo.\n", "P:Three."])

    def test_stopping_claudish_during_a_streamed_reply_keeps_its_hidden_parts(self):
        self.assertEqual(self.show("One.\n", 0, False), "")
        (self.home / "claudish-off").touch()
        self.assertEqual(self.show("Two.", 1, True), "One.\nTwo.")

    def test_claudish_gets_everything_without_plamo(self):
        del self.env["PLAMO_HOOK"]
        self.chosen.touch()
        self.assertEqual(self.show("Done."), "G:Done.")

    def test_ending_the_hook_ends_the_wait_of_claudish(self):
        (self.home / "gpu-busy").touch()
        waiting = self.part("Done.")
        self.wait_for_claudish()
        waiting.terminate()
        # The pipe closes only when claudish has ended too.
        self.assertEqual(waiting.communicate(timeout=10)[0], "")


if __name__ == "__main__":
    unittest.main()
