"""Run the hook with the real library and a fake llama-server on the CPU port. The hook and what it imports are on PYTHONPATH."""

from contextlib import redirect_stdout
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import tempfile
import threading
import unittest
from unittest import mock

import hook
from plamo_translate import queue_client


class HookTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch.dict("os.environ", {"XDG_RUNTIME_DIR": self.enterContext(tempfile.TemporaryDirectory())}))
        self.enterContext(mock.patch.object(queue_client, "_STARTUP_TIMEOUT", 0.6))
        self.enterContext(mock.patch.object(queue_client, "GPU_QUEUE", "/nonexistent"))
        self.requests = []

    def llama(self, translate):
        test = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def reply(self, body):
                self.send_response(200)
                self.end_headers()
                self.wfile.write(json.dumps(body).encode())

            def do_GET(self):
                self.reply({"status": "ok", "default_generation_settings": {"n_ctx": 8192}})

            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                test.requests.append(request)
                self.reply({"choices": [{"message": {"content": translate(request["messages"][-1]["content"])}, "finish_reason": "stop"}]})

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.enterContext(mock.patch.object(queue_client, "_CPU_PORT", server.server_port))

    def run_hook(self, **event):
        event |= {"session_id": "session"}
        output = io.StringIO()
        with mock.patch("sys.stdin", io.StringIO(json.dumps(event))), redirect_stdout(output):
            hook.main()
        return json.loads(output.getvalue())["hookSpecificOutput"] if output.getvalue() else None

    def say(self, prompt):
        self.assertIsNone(self.run_hook(hook_event_name="UserPromptSubmit", prompt=prompt))

    def show(self, delta, index=0, final=True):
        """Return what the user sees for one part of a message."""
        output = self.run_hook(hook_event_name="MessageDisplay", message_id="message", index=index, final=final, delta=delta)
        return output["displayContent"] if output else delta

    def ask(self, *labels):
        options = [{"label": label, "description": "Details."} for label in labels]
        question = {"question": "Continue?", "header": "Next", "multiSelect": False, "options": options}
        output = self.run_hook(hook_event_name="PreToolUse", tool_name="AskUserQuestion", tool_input={"questions": [question]})
        return output["updatedInput"]["questions"][0]

    def test_english_stays_when_no_server_answers(self):
        self.enterContext(mock.patch.object(queue_client, "_CPU_PORT", 9))
        self.assertEqual(self.show("Done."), "Done.")

    def test_japanese_reply_does_not_ask_for_a_server(self):
        self.enterContext(mock.patch.object(hook, "translation_lease", side_effect=AssertionError))
        self.assertEqual(self.show("終わりました。"), "終わりました。")

    def test_code_block_that_spans_the_parts_of_a_streamed_message(self):
        self.llama(lambda text: "訳文")
        parts = ["Look.\n```sh\n", "echo hello world\n", "```\nThat is all.\n", ""]
        shown = [self.show(part, index, index == 3) for index, part in enumerate(parts)]
        self.assertEqual(shown, ["訳文\n```sh\n", "echo hello world\n", "```\n訳文\n", ""])
        self.assertEqual([request["messages"][-1]["content"] for request in self.requests], ["Look.", "That is all."])

    def test_conversation_is_context_for_the_next_reply(self):
        self.llama(lambda text: f"訳:{text}")
        self.show("The worktree is clean.")
        self.say("作業ツリーは？")
        self.say("<task-notification>\n<status>completed</status>\n</task-notification>")
        self.show("I removed it.")
        self.assertEqual(self.requests[-1]["chat_template_kwargs"]["context"].strip(), "作業ツリーは？")
        self.assertEqual([message["content"] for message in self.requests[-1]["messages"]], [
            "The worktree is clean.", "訳:The worktree is clean.", "I removed it.",
        ])

    def test_question_and_choices_are_translated(self):
        words = {"Continue?": "続けますか？", "Next": "次", "Yes": "はい", "No": "いいえ", "Details.": "詳細です。"}
        self.llama(words.get)
        self.assertEqual(self.ask("Yes", "No"), {
            "question": "続けますか？", "header": "次", "multiSelect": False,
            "options": [{"label": "はい", "description": "詳細です。"}, {"label": "いいえ", "description": "詳細です。"}],
        })

    def test_choices_stay_distinct(self):
        self.llama(lambda text: "削除")
        self.assertEqual([option["label"] for option in self.ask("Delete", "Remove")["options"]], ["Delete", "Remove"])

    def test_message_sent_during_the_work_is_translated(self):
        self.llama(lambda text: "下書きです。")
        event = {"hook_event_name": "PreToolUse", "tool_name": "mcp__t3-code__send_to_user"}
        output = self.run_hook(**event, tool_input={"message": "A draft."})
        self.assertEqual(output["updatedInput"], {"message": "下書きです。"})
        self.assertIsNone(self.run_hook(**event, tool_input={"message": "下書きです。"}))


if __name__ == "__main__":
    unittest.main()
