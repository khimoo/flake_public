"""Run the hook with the real claudish scripts and a fake model server.

Arguments: hook.py and the claudish source. What the hook imports is on PYTHONPATH.
"""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest

HOOK, CLAUDISH = sys.argv.pop(1), sys.argv.pop(1)


class HookTests(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.rewrite = lambda text: f"G:{text}"
        self.asked = threading.Event()
        self.gpu_free = threading.Event()
        self.gpu_free.set()
        self.addCleanup(self.gpu_free.set)
        test = self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                test.asked.set()
                test.gpu_free.wait()
                test.instructions = request["messages"][0]["content"]
                message = {"content": test.rewrite(request["messages"][-1]["content"])}
                try:
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(json.dumps({"choices": [{"message": message, "finish_reason": "stop"}]}).encode())
                except BrokenPipeError:
                    pass

            def log_message(self, *args):
                pass

        server = self.enterContext(ThreadingHTTPServer(("127.0.0.1", 0), Handler))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.shutdown)
        self.env = {
            "PATH": os.environ["PATH"], "HOME": str(self.home), "TMPDIR": str(self.home), "PYTHONPATH": os.environ["PYTHONPATH"],
            "CLAUDISH_SOURCE": CLAUDISH, "CLAUDISH_PROVIDER": "openai", "CLAUDISH_MODEL": "model",
            "CLAUDISH_OPENAI_URL": f"http://127.0.0.1:{server.server_port}", "CLAUDISH_LANG": "Japanese",
            "CLAUDISH_MODE": "replace", "CLAUDISH_MIN_CHARS": "1",
        }

    def start(self, **event):
        hook = subprocess.Popen([sys.executable, "-B", HOOK], env=self.env, cwd=self.home, text=True,
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.addCleanup(hook.wait)
        self.addCleanup(hook.kill)
        json.dump({"session_id": "session"} | event, hook.stdin)
        hook.stdin.close()
        hook.stdin = None
        return hook

    def finish(self, hook):
        output = hook.communicate(timeout=20)[0]
        self.assertEqual(hook.returncode, 0)
        return json.loads(output)["hookSpecificOutput"] if output else {}

    def part(self, delta, index=0, final=True, **event):
        return self.start(hook_event_name="MessageDisplay", message_id="message", index=index, final=final, delta=delta, **event)

    def show(self, *args, **event):
        return self.finish(self.part(*args, **event)).get("displayContent")

    def tool(self, name, **tool_input):
        return self.start(hook_event_name="PreToolUse", tool_name=name, tool_input=tool_input)

    def ask(self):
        option = {"label": "Yes", "description": "Do it."}, {"label": "No", "description": "Stop."}
        question = {"question": "Continue?", "header": "Next", "multiSelect": False, "options": list(option)}
        question, = self.finish(self.tool("AskUserQuestion", questions=[question]))["updatedInput"]["questions"]
        return question

    def test_streamed_reply_is_rewritten_whole(self):
        self.assertEqual([self.show("One.\n", 0, False), self.show("Two.", 1, True)], ["", "G:One.\nTwo."])

    def test_model_learns_the_question_of_the_user_and_not_an_automatic_message(self):
        def user(text, **entry):
            return json.dumps({"type": "user", "message": {"role": "user", "content": text}} | entry) + "\n"

        transcript = self.home / "transcript.jsonl"
        summary = user("A summary.", isCompactSummary=True)
        notice = user("A task ended.", origin={"kind": "task-notification"})
        transcript.write_text(user("Why?") + summary + notice)
        self.show("Because.", transcript_path=str(transcript))
        self.assertIn('the user asked the assistant: "Why?"', self.instructions)
        transcript.write_text(summary + notice)
        self.show("Because.", transcript_path=str(transcript))
        self.assertNotIn("the user asked the assistant", self.instructions)

    def test_ending_the_hook_ends_the_request_that_waits_for_the_gpu(self):
        self.gpu_free.clear()
        waiting = self.part("Done.")
        self.assertTrue(self.asked.wait(10))
        waiting.terminate()
        # The pipe closes only when the scripts of claudish have ended too.
        self.assertEqual(waiting.communicate(timeout=10)[0], "")

    def test_session_starts_with_a_notice_about_the_changed_style(self):
        (self.home / ".claude").mkdir()
        (self.home / ".claude" / "claudish-style").write_text("tldr")
        output = self.start(hook_event_name="SessionStart").communicate(timeout=20)[0]
        self.assertIn("style=tldr", json.loads(output)["systemMessage"])

    def test_each_text_of_a_question_returns_to_its_place(self):
        self.rewrite = lambda text: text.replace("] ", "] G:")
        self.assertEqual(self.ask(), {"question": "G:Continue?", "header": "G:Next", "multiSelect": False, "options": [
            {"label": "G:Yes", "description": "G:Do it."}, {"label": "G:No", "description": "G:Stop."}]})

    def test_question_survives_a_model_that_drops_the_numbers(self):
        self.rewrite = lambda text: "mixed up" if text.startswith("[1]") else f"G:{text}"
        self.assertEqual([option["label"] for option in self.ask()["options"]], ["G:Yes", "G:No"])


if __name__ == "__main__":
    unittest.main()
