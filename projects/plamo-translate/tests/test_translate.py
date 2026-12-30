from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

from plamo_translate import markdown, queue_client
from plamo_translate.translate import Translator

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


class TranslateTest(unittest.TestCase):
    def setUp(self):
        self.directory = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(mock.patch.object(queue_client, "_STARTUP_TIMEOUT", 0.6))
        self.enterContext(mock.patch.object(queue_client, "_GPU_WAIT", 1))
        self.enterContext(mock.patch.object(queue_client, "GPU_QUEUE", "/nonexistent"))
        self.calls = self.directory / "calls"
        self.requests = []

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
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.enterContext(mock.patch.object(queue_client, port_name, server.server_port))
        return texts

    def queue(self, script=""):
        path = self.directory / "gpu-queue"
        path.write_text(QUEUE.format(python=sys.executable, log=str(self.calls), script=script))
        path.chmod(0o755)
        self.enterContext(mock.patch.object(queue_client, "GPU_QUEUE", str(path)))

    def translate(self, text, **conversation):
        """Return the translation, and what the caller learns about it: whether the CPU made it, and how many parts failed."""
        with queue_client.translation_lease() as server:
            translator = Translator(server, time.monotonic() + 30, **conversation)
            return translator.markdown(text), server.on_cpu, translator.failures

    def test_text_is_translated_by_one_gpu_task(self):
        self.queue()
        self.llama("_GPU_PORT", lambda text: text.replace("Open", "開く").replace("Then run it.", "次に実行します。"))
        self.assertEqual(self.translate("Open `a.toml`.\n\n```sh\n# Open it\n```\n\nThen run it.\n"),
                         ("開く `a.toml`.\n\n```sh\n# Open it\n```\n\n次に実行します。\n", False, 0))
        self.assertEqual(self.calls.read_text(), "try plamo-8b\nend\n")

    def test_cpu_translates_when_the_gpu_is_unavailable(self):
        self.llama("_CPU_PORT", lambda text: "できました。")
        with self.subTest("no queue"):
            self.assertEqual(self.translate("Done."), ("できました。", True, 0))
        for name, script, level in (
            ("busy", "sys.exit(75)", "INFO"),
            ("wrong declaration", "sys.exit('no task plamo-8b')", "WARNING"),
            ("no answer", "import time; time.sleep(60)", "INFO"),
        ):
            with self.subTest(name):
                self.queue(script)
                with self.assertLogs(queue_client.logger, "INFO") as logs:
                    self.assertEqual(self.translate("Done."), ("できました。", True, 0))
                self.assertEqual(logs.records[0].levelname, level)

    def test_cpu_translates_when_the_gpu_server_does_not_start(self):
        self.llama("_GPU_PORT", lambda text: "", healthy=False)
        self.llama("_CPU_PORT", lambda text: "できました。")
        for name, script in (("hangs", ""), ("ends", "print('started'); sys.exit(75)")):
            with self.subTest(name):
                self.queue(script)
                self.assertEqual(self.translate("Done."), ("できました。", True, 0))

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
                self.llama("_CPU_PORT", lambda text: "できました。")
                self.assertEqual(self.translate("Done."), ("できました。", True, 0))
                self.assertTrue(self.calls.read_text().endswith("end\n"))
                self.llama("_CPU_PORT", lambda text: "", props=props)
                with self.assertRaises(queue_client.TranslationError):
                    self.translate("Done.")

    def test_failed_translation_is_not_sent_to_the_other_server(self):
        self.queue()
        self.llama("_GPU_PORT", lambda text: None)
        texts = self.llama("_CPU_PORT", lambda text: "できました。")
        self.assertEqual(self.translate("Done."), ("Done.", False, 1))
        self.assertEqual(texts, [])

    def test_no_server_is_an_error(self):
        self.llama("_CPU_PORT", lambda text: "", healthy=False)
        with self.assertRaises(queue_client.TranslationError):
            self.translate("Done.")

    def test_only_the_failed_part_stays_as_it_is(self):
        long = "This part fails. " * 106
        self.llama("_CPU_PORT", lambda text: None if "fails" in text else "訳しました。")
        self.assertEqual(self.translate(f"First.\n\n{long}\n\nLast.\n"), (f"訳しました。\n\n{long}\n\n訳しました。\n", True, 1))

    def test_translation_that_loses_code_is_not_used(self):
        self.llama("_CPU_PORT", lambda text: "実行します。")
        self.assertEqual(self.translate("Run `rm x`."), ("Run `rm x`.", True, 1))

    def test_long_conversation_leaves_room_for_the_translation(self):
        size = 2048
        self.llama("_CPU_PORT", lambda text: "訳文です。" * 60, size=size)
        pairs = [(f"Reply {number}. " + "It works. " * 60, "訳文です。" * 60) for number in range(12)]
        self.translate("The last reply. " + "It works. " * 60, said=["長い貼り付け" * 5000], pairs=pairs)
        request = self.requests[-1]
        prompt = request["chat_template_kwargs"]["context"] + "".join(m["content"] for m in request["messages"])
        # PLaMo needs about one token for 4.5 characters of English and for 2.2 of Japanese.
        japanese = sum(not ch.isascii() for ch in prompt)
        self.assertLess((len(prompt) - japanese) / 4.5 + japanese / 2.2 + request["max_tokens"], size)


if __name__ == "__main__":
    unittest.main()
