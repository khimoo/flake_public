"""Runs the real pi with the generated ~/.pi/agent against a provider that plays back scripted tool calls."""
import json
import os
import re
import shutil
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

MODELS = json.loads(Path(os.environ["PI_MODELS_JSON"]).read_text())
NUDGE = "[local-loop-guard]"


def read(path, **args):
    return "read", {"path": path, **args}


def write(path, content):
    return "write", {"path": path, "content": content}


def bash(command):
    return "bash", {"command": command}


class PiTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name) / "home"
        self.work = Path(tmp.name) / "work"
        self.work.mkdir()
        agent = self.home / ".pi/agent"
        (agent / "extensions").mkdir(parents=True)
        shutil.copyfile(os.environ["PI_MODELS_JSON"], agent / "models.json")
        shutil.copy(os.environ["PI_LOOP_GUARD"], agent / "extensions/local-loop-guard.ts")

    def pi(self, *args):
        env = {**os.environ, "HOME": str(self.home), "PI_OFFLINE": "1"}
        res = subprocess.run(
            ["pi", *args], cwd=self.work, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=120
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertNotIn("extension_error", res.stdout)
        return res.stdout + res.stderr

    def play(self, calls, provider="local-router"):
        """The tool outputs the model received for the calls, one call per turn."""
        config = MODELS["providers"][provider]
        requests, paths = [], []

        class Provider(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                paths.append(self.path)
                requests.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                turn = len(requests) - 1
                if turn < len(calls):
                    name, arguments = calls[turn]
                    function = {"name": name, "arguments": json.dumps(arguments)}
                    delta = {"tool_calls": [{"index": 0, "id": f"call{turn}", "type": "function", "function": function}]}
                    reason = "tool_calls"
                else:
                    delta, reason = {"content": "done"}, "stop"
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                for choice in ({"delta": {"role": "assistant", **delta}}, {"delta": {}, "finish_reason": reason}):
                    chunk = {"id": "x", "object": "chat.completion.chunk", "choices": [{"index": 0, **choice}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")

        server = ThreadingHTTPServer(("127.0.0.1", 0), Provider)
        path = urlparse(config["baseUrl"]).path
        here = {**config, "baseUrl": f"http://127.0.0.1:{server.server_port}{path}"}
        (self.home / ".pi/agent/models.json").write_text(json.dumps({"providers": {provider: here}}))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            self.pi("--mode", "json", "--model", f"{provider}/{config['models'][0]['id']}", "go")
        finally:
            server.shutdown()
            server.server_close()
        self.assertEqual(len(requests), len(calls) + 1)
        self.assertEqual(set(paths), {f"{path}/chat/completions"})
        self.assertEqual(requests[0]["model"], config["models"][0]["id"])
        outputs = [m["content"] for m in requests[-1]["messages"] if m["role"] == "tool"]
        return [o if isinstance(o, str) else "\n".join(b["text"] for b in o) for o in outputs]

    def test_every_generated_model_is_usable(self):
        listed = self.pi("--list-models")
        for provider, config in MODELS["providers"].items():
            self.assertRegex(listed, rf"{re.escape(provider)}\s+{re.escape(config['models'][0]['id'])}")
            self.assertEqual(self.play([bash("echo hi")], provider), ["hi\n"])

    def test_repeated_read_is_nudged_until_the_file_is_edited(self):
        (self.work / "a").write_text("one\n")
        edit = ("edit", {"path": "a", "edits": [{"oldText": "one", "newText": "two"}]})
        same = [read("a"), read("./a"), read("a")]
        out = self.play([*same, edit, *same])
        self.assertEqual([NUDGE in o for o in out], [False, False, True, False, False, False, True])
        self.assertTrue(all("one" in o for o in out[:3]) and all("two" in o for o in out[4:]))

    def test_other_ranges_and_changed_content_are_not_repeats(self):
        (self.work / "a").write_text("1\n2\n3\n")
        out = self.play(
            [read("a", offset=1, limit=1), read("a", offset=2, limit=1), read("a", offset=3, limit=1), read("a")]
            + [bash("echo 4 >> a"), read("a"), bash("echo 5 >> a"), read("a")]
        )
        self.assertFalse([o for o in out if NUDGE in o])

    def test_reads_without_an_edit_have_a_budget(self):
        for i in range(15):
            (self.work / str(i)).write_text(f"{i}\n")
        reads = [read(str(i)) if i % 2 else bash(f"cat {i} 2>/dev/null | head") for i in range(15)]
        out = self.play([*reads[:14], write("new", "x"), *reads])
        self.assertEqual([i for i, o in enumerate(out) if NUDGE in o], [29])

    def test_huge_outputs_keep_head_and_tail(self):
        lines = [f"line {i} 日本語😀" for i in range(1, 2001)]
        (self.work / "big").write_text("\n".join(lines) + "\n")
        out = self.play([read("big"), bash("cat big"), bash("head -c 45000 /dev/zero | tr '\\0' x")])
        for text in out:
            self.assertLess(len(text), 24000)
            self.assertIn("omitted", text)
        for text in out[:2]:
            self.assertIn(lines[0], text)
            self.assertIn(lines[-1], text)
        # The offset that the model is told to continue from is the first line it has not seen.
        offset = int(re.search(r"Continue with offset=(\d+)", out[0])[1])
        self.assertIn(lines[offset - 2] + "\n", out[0])
        self.assertNotIn(lines[offset - 1] + "\n", out[0])


if __name__ == "__main__":
    unittest.main()
