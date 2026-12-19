"""Two independent Hermes interpreters share the GPU queue daemon and one HTTP server.

Arguments: the gpu-queue package and the plamo-translate plugin directory.
"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

QUEUE = Path(sys.argv.pop(1)) / "lib" / "gpu-queue"
PLUGIN = Path(sys.argv.pop(1))


def until(predicate):
    end = time.monotonic() + 5
    while not predicate():
        if time.monotonic() > end:
            raise AssertionError(predicate)
        time.sleep(0.01)


CLIENT = """
import importlib, sys
from pathlib import Path
plugin = importlib.import_module("plamo-translate")
transport = importlib.import_module("plamo-translate.queue_client")
transport._SERVER_PORT = int(sys.argv[1])
Path(sys.argv[2]).touch()
reply = plugin._on_transform_llm_output(
    response_text="Here is the answer.", model=sys.argv[2], session_id=sys.argv[2])
assert reply == "答えです。", reply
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
        self.respond({"status": "ok"})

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
        # Hermes finds the plugin as ~/.hermes/plugins/plamo-translate.
        plugins = root / "plugins"
        plugins.mkdir()
        (plugins / "plamo-translate").symlink_to(PLUGIN)
        env = dict(os.environ, HOME=str(root), XDG_RUNTIME_DIR=str(root),
                   PYTHONPATH=os.pathsep.join((str(QUEUE), str(plugins), os.getenv("PYTHONPATH", ""))))

        def start(*args):
            proc = subprocess.Popen([sys.executable, "-B", "-c", *args], env=env, cwd=root)
            self.addCleanup(proc.wait)
            self.addCleanup(proc.kill)
            return proc

        game = root / "game"
        game.touch()
        start(DAEMON, SERVER, port)
        until((root / "gpu-queue.sock").exists)
        models = ["claude-test", "gpt-test"]
        clients = [start(CLIENT, port, model) for model in models]
        until(lambda: all((root / model).exists() for model in models))
        time.sleep(0.4)
        self.assertTrue(all(c.poll() is None for c in clients))
        self.assertFalse((root / "starts").exists())
        game.unlink()
        for client in clients:
            self.assertEqual(client.wait(8), 0)
        self.assertEqual((root / "starts").read_text(), "started\n")


if __name__ == "__main__":
    unittest.main()
