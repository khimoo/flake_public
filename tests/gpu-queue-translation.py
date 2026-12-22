"""Two Claude Code hooks share the GPU queue daemon and one HTTP server.

Arguments: the gpu-queue package and the plamo-translate package.
"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

QUEUE = Path(sys.argv.pop(1)) / "lib" / "gpu-queue"
HOOK = Path(sys.argv.pop(1))


def until(predicate):
    end = time.monotonic() + 5
    while not predicate():
        if time.monotonic() > end:
            raise AssertionError(predicate)
        time.sleep(0.01)


CLIENT = """
import io, json, sys
from pathlib import Path
from plamo_translate import __main__ as hook, queue_client
queue_client._GPU_PORT = int(sys.argv[1])
Path(sys.argv[2]).touch()
sys.stdin = io.StringIO(json.dumps({
    "hook_event_name": "MessageDisplay", "session_id": sys.argv[2], "message_id": "message",
    "index": 0, "final": True, "delta": "Here is the answer.", "transcript_path": sys.argv[2]}))
sys.stdout = io.StringIO()
hook.main()
shown = json.loads(sys.stdout.getvalue())["hookSpecificOutput"]["displayContent"]
assert shown == "答えです。", shown
"""
DAEMON = """
import gpu_queue, sys
from pathlib import Path
gpu_queue.serve([sys.executable, "-c", sys.argv[1], sys.argv[2]], Path("game").exists, idle=1)
"""
SERVER = """
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
import json, sys, time

class HTTP(BaseHTTPRequestHandler):
    def respond(self, payload):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(payload).encode())

    def do_GET(self):
        self.respond({"status": "ok", "default_generation_settings": {"n_ctx": 8192}})

    def do_POST(self):
        with open("busy", "x"):
            data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert data["chat_template_kwargs"]["target_lang"] == "ja"
            time.sleep(0.1)
        Path("busy").unlink()
        self.respond({"choices": [{"message": {"content": "答えです。"}}]})

server = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), HTTP)
with open("starts", "a") as log:
    print("started", file=log)
server.serve_forever()
"""


class TranslationTests(unittest.TestCase):
    def test_queued_replies(self):
        import socket

        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = str(probe.getsockname()[1])
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        env = dict(os.environ, HOME=str(root), XDG_RUNTIME_DIR=str(root),
                   CLAUDE_CODE_ENTRYPOINT="cli", CLAUDE_PID=str(os.getpid()),
                   PYTHONPATH=os.pathsep.join((str(QUEUE), str(HOOK / "lib"), os.getenv("PYTHONPATH", ""))))

        def start(*args):
            proc = subprocess.Popen([sys.executable, "-B", "-c", *args], env=env, cwd=root)
            self.addCleanup(proc.wait)
            self.addCleanup(proc.kill)
            return proc

        game = root / "game"
        game.touch()
        start(DAEMON, SERVER, port)
        until((root / "gpu-queue.sock").exists)
        sessions = ["first", "second"]
        clients = [start(CLIENT, port, session) for session in sessions]
        until(lambda: all((root / session).exists() for session in sessions))
        time.sleep(0.4)
        self.assertTrue(all(c.poll() is None for c in clients))
        self.assertFalse((root / "starts").exists())
        game.unlink()
        for client in clients:
            self.assertEqual(client.wait(8), 0)
        self.assertEqual((root / "starts").read_text(), "started\n")


if __name__ == "__main__":
    unittest.main()
