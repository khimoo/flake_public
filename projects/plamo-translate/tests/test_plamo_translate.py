from contextlib import redirect_stdout
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock

from plamo_translate import __main__ as hook, markdown, queue_client

# gpu-queue as this package uses it: `try plamo-8b` runs the script of the test, or the task until its stdin closes.
QUEUE = """#!{python}
import sys
from pathlib import Path
log = Path({log!r}).open("a", buffering=1)
print(*sys.argv[1:], file=log)
{script}
print("started", flush=True)
sys.stdin.read()
print("end", file=log)
"""


class MarkdownTest(unittest.TestCase):
    def test_kept_parts_survive_a_translation_that_moves_them(self):
        text = "Run `nix build` and read [the `docs`](https://example.com/a) at https://example.com/b."
        protected, kept = markdown.protect(text)
        self.assertNotIn("nix build", protected)
        self.assertNotIn("example.com", protected)
        self.assertEqual(markdown.restore(protected, kept), text)
        self.assertIsNone(markdown.restore("訳文", kept))

    def test_chunks_join_to_the_text(self):
        text = "\n\nOne.\n\n\n- two\n- three\n\n" + "A long line.\n" * 20 + "\nEnd.\n"
        chunks = list(markdown.split_chunks(text, 60))
        self.assertEqual("".join(chunks), text)
        self.assertLessEqual(max(map(len, chunks)), 60)

    def test_only_english_prose_needs_translation(self):
        for text, expected in (("It works.", True), ("動きます。", False), ("Nix の flake を直しました。", False), ("---\n1. ", False)):
            self.assertEqual(markdown.needs_translation(text), expected, text)


class HookTest(unittest.TestCase):
    def setUp(self):
        self.runtime = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(mock.patch.dict("os.environ", {"XDG_RUNTIME_DIR": str(self.runtime)}))
        self.claude("cli")
        self.enterContext(mock.patch.object(queue_client, "_STARTUP_TIMEOUT", 0.6))
        self.enterContext(mock.patch.object(queue_client, "_GPU_WAIT", 1))
        self.enterContext(mock.patch.object(queue_client, "GPU_QUEUE", "/nonexistent"))
        self.calls = self.runtime / "calls"
        self.requests = []

    def claude(self, entrypoint, **started_with):
        """Run the next hooks as children of a Claude Code process that was started with these variables."""
        process = subprocess.Popen(["sleep", "60"], env={"PATH": os.environ["PATH"]} | started_with)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        self.enterContext(
            mock.patch.dict("os.environ", {"CLAUDE_CODE_ENTRYPOINT": entrypoint, "CLAUDE_PID": str(process.pid)})
        )

    def serve(self, server):
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

    def llama(self, port_name, translate, healthy=True, size=8192, props=None):
        """Run a llama-server on the port that the client reads from port_name. Return the texts it was given.

        props replaces the whole HTTP answer to GET /props."""
        texts = []
        test = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def reply(self, status, body):
                self.send_response(status)
                self.end_headers()
                self.wfile.write(json.dumps(body).encode())

            def do_GET(self):
                if props and self.path == "/props":
                    self.wfile.write(props)
                    return
                self.reply(200 if healthy else 503, {"status": "ok", "default_generation_settings": {"n_ctx": size}})

            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                messages = request["messages"]
                test.requests.append(request)
                texts.append(messages[-1]["content"])
                reply = translate(messages[-1]["content"])
                if reply is None:
                    self.reply(500, {})
                else:
                    self.reply(200, {"choices": [{"message": {"content": reply}, "finish_reason": "stop"}]})

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.serve(server)
        self.enterContext(mock.patch.object(queue_client, port_name, server.server_port))
        return texts

    def queue(self, script=""):
        path = self.runtime / "gpu-queue"
        path.write_text(QUEUE.format(python=sys.executable, log=str(self.calls), script=script))
        path.chmod(0o755)
        self.enterContext(mock.patch.object(queue_client, "GPU_QUEUE", str(path)))

    def run_hook(self, **event):
        event |= {"session_id": "session"}
        output = io.StringIO()
        with mock.patch("sys.stdin", io.StringIO(json.dumps(event))), redirect_stdout(output):
            hook.main()
        return json.loads(output.getvalue())["hookSpecificOutput"] if output.getvalue() else None

    def say(self, prompt):
        self.assertIsNone(self.run_hook(hook_event_name="UserPromptSubmit", prompt=prompt))

    def show(self, delta, index=0, final=True, **event):
        """Return what the user sees for one part of a message."""
        output = self.run_hook(
            hook_event_name="MessageDisplay", message_id="message", index=index, final=final, delta=delta, **event
        )
        return output["displayContent"] if output else delta

    def test_only_a_session_that_the_user_reads_is_translated(self):
        self.llama("CPU_PORT", lambda text: "できました。")
        for name, entrypoint, started_with, translated in (
            ("terminal", "cli", {}, True),
            ("T3 Code", "t3-code", {}, True),
            ("Hermes", "hermes-agent", {}, True),
            ("claude -p", "sdk-cli", {}, False),
            ("claude -p in the shell of Claude", "t3-code", {"CLAUDECODE": "1"}, False),
        ):
            with self.subTest(name):
                self.claude(entrypoint, **started_with)
                self.assertEqual(self.show("Done."), "できました。" if translated else "Done.")
                self.assertEqual(self.run_hook(hook_event_name="SessionStart", source="startup") is not None, translated)

    def test_subagent_reply_stays_english(self):
        self.llama("CPU_PORT", lambda text: "できました。")
        self.assertEqual(self.show("Done.", agent_id="agent"), "Done.")

    def test_reply_is_translated_by_one_gpu_task(self):
        self.queue()
        self.llama("_GPU_PORT", lambda text: text.replace("Open", "開く").replace("Then run it.", "次に実行します。"))
        shown = self.show("Open `a.toml`.\n\n```sh\n# Open it\n```\n\nThen run it.\n")
        self.assertEqual(shown, "開く `a.toml`.\n\n```sh\n# Open it\n```\n\n次に実行します。\n")
        self.assertEqual(self.calls.read_text(), "try plamo-8b\nend\n")

    def test_cpu_translates_when_the_gpu_is_unavailable(self):
        self.llama("CPU_PORT", lambda text: "できました。")
        with self.subTest("no queue"):
            self.assertEqual(self.show("Done."), "できました。")
        for name, script, level in (
            ("busy", "sys.exit(75)", "INFO"),
            ("wrong declaration", "sys.exit('no task plamo-8b')", "WARNING"),
            ("no answer", "import time; time.sleep(60)", "INFO"),
        ):
            with self.subTest(name):
                self.queue(script)
                with self.assertLogs(queue_client.logger, "INFO") as logs:
                    self.assertEqual(self.show("Done."), "できました。")
                self.assertEqual(logs.records[0].levelname, level)

    def test_cpu_translates_when_the_gpu_server_does_not_start(self):
        self.llama("_GPU_PORT", lambda text: "", healthy=False)
        self.llama("CPU_PORT", lambda text: "できました。")
        for name, script in (("hangs", ""), ("ends", "print('started'); sys.exit(75)")):
            with self.subTest(name):
                self.queue(script)
                self.assertEqual(self.show("Done."), "できました。")

    def test_server_that_does_not_tell_its_size_is_not_used(self):
        ok = b"HTTP/1.0 200 OK\r\n"
        sized = ok + b'\r\n{"default_generation_settings": {"n_ctx": %s}}'
        for name, props in (
            ("no HTTP", b"junk\r\n\r\n"),
            ("cut off", ok + b"Content-Length: 99\r\n\r\n{}"),
            ("no JSON", ok + b"\r\n{"),
            ("no size", ok + b"\r\n{}"),
            ("no number", sized % b'"8192"'),
            ("true", sized % b"true"),
            ("false", sized % b"false"),
            ("zero", sized % b"0"),
            ("negative", sized % b"-1"),
        ):
            with self.subTest(name):
                self.queue()
                self.llama("_GPU_PORT", lambda text: "", props=props)
                self.llama("CPU_PORT", lambda text: "できました。")
                self.assertEqual(self.show("Done."), "できました。")
                self.assertTrue(self.calls.read_text().endswith("end\n"))
                self.llama("CPU_PORT", lambda text: "", props=props)
                self.assertEqual(self.show("Done."), "Done.")

    def test_failed_translation_is_not_sent_to_the_other_server(self):
        self.queue()
        self.llama("_GPU_PORT", lambda text: None)
        texts = self.llama("CPU_PORT", lambda text: "できました。")
        self.assertEqual(self.show("Done."), "Done.")
        self.assertEqual(texts, [])

    def test_english_stays_when_no_server_answers(self):
        self.llama("CPU_PORT", lambda text: "", healthy=False)
        self.assertEqual(self.show("Done."), "Done.")

    def test_only_the_failed_part_stays_english(self):
        long = "This part fails. " * 106
        self.llama("CPU_PORT", lambda text: None if "fails" in text else "訳しました。")
        self.assertEqual(self.show(f"First.\n\n{long}\n\nLast.\n"), f"訳しました。\n\n{long}\n\n訳しました。\n")

    def test_translation_that_loses_code_is_not_shown(self):
        self.llama("CPU_PORT", lambda text: "実行します。")
        self.assertEqual(self.show("Run `rm x`."), "Run `rm x`.")

    def test_japanese_reply_does_not_wait_for_a_server(self):
        self.queue()
        self.assertEqual(self.show("終わりました。"), "終わりました。")
        self.assertFalse(self.calls.exists())

    def test_code_block_that_spans_the_parts_of_a_streamed_message(self):
        texts = self.llama("CPU_PORT", lambda text: "訳文")
        parts = ["Look.\n```sh\n", "echo hello world\n", "```\nThat is all.\n", ""]
        shown = [self.show(part, index, index == 3) for index, part in enumerate(parts)]
        self.assertEqual(shown, ["訳文\n```sh\n", "echo hello world\n", "```\n訳文\n", ""])
        self.assertEqual(texts, ["Look.", "That is all."])

    def test_conversation_is_context_for_the_next_reply(self):
        self.llama("CPU_PORT", lambda text: f"訳:{text}")
        self.show("The worktree is clean.")
        self.say("作業ツリーは？")
        self.say("<task-notification>\n<status>completed</status>\n</task-notification>")
        self.show("I removed it.")
        self.assertEqual(self.requests[-1]["chat_template_kwargs"]["context"].strip(), "作業ツリーは？")
        self.assertEqual([message["content"] for message in self.requests[-1]["messages"]], [
            "The worktree is clean.", "訳:The worktree is clean.", "I removed it.",
        ])

    def test_long_conversation_leaves_room_for_the_reply(self):
        size = 2048
        self.llama("CPU_PORT", lambda text: "訳文です。" * 60, size=size)
        self.say("長い貼り付け" * 5000)
        for number in range(12):
            self.show(f"Reply {number}. " + "It works. " * 60)
        request = self.requests[-1]
        prompt = request["chat_template_kwargs"]["context"] + "".join(m["content"] for m in request["messages"])
        # PLaMo needs about one token for 4.5 characters of English and for 2.2 of Japanese.
        japanese = sum(not ch.isascii() for ch in prompt)
        self.assertLess((len(prompt) - japanese) / 4.5 + japanese / 2.2 + request["max_tokens"], size)

    def ask(self, *labels):
        options = [{"label": label, "description": "Details."} for label in labels]
        question = {"question": "Continue?", "header": "Next", "multiSelect": False, "options": options}
        output = self.run_hook(
            hook_event_name="PreToolUse", tool_name="AskUserQuestion", tool_input={"questions": [question]}
        )
        return output["updatedInput"]["questions"][0]

    def test_question_and_choices_are_translated(self):
        words = {"Continue?": "続けますか？", "Next": "次", "Yes": "はい", "No": "いいえ", "Details.": "詳細です。"}
        self.llama("CPU_PORT", words.get)
        self.assertEqual(self.ask("Yes", "No"), {
            "question": "続けますか？", "header": "次", "multiSelect": False,
            "options": [{"label": "はい", "description": "詳細です。"}, {"label": "いいえ", "description": "詳細です。"}],
        })

    def test_choices_stay_distinct(self):
        self.llama("CPU_PORT", lambda text: "削除")
        self.assertEqual([option["label"] for option in self.ask("Delete", "Remove")["options"]], ["Delete", "Remove"])

    def test_message_sent_during_the_work_is_translated(self):
        self.llama("CPU_PORT", lambda text: "下書きです。")
        event = {"hook_event_name": "PreToolUse", "tool_name": "mcp__t3-code__send_to_user"}
        output = self.run_hook(**event, tool_input={"message": "A draft."})
        self.assertEqual(output["updatedInput"], {"message": "下書きです。"})
        self.assertIsNone(self.run_hook(**event, tool_input={"message": "下書きです。"}))


if __name__ == "__main__":
    unittest.main()
