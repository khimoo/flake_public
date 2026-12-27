"""A llama-server that answers every text with SENTENCE.

    llama_server.py PORT SENTENCE
"""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import sys
import time

port, sentence = sys.argv[1:]


class Handler(BaseHTTPRequestHandler):
    def answer(self, body):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())

    def do_GET(self):
        self.answer({"status": "ok", "default_generation_settings": {"n_ctx": 8192}})

    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        while Path("/run/fake/hold-translation").exists():
            time.sleep(0.02)
        self.answer({"choices": [{"message": {"content": sentence}, "finish_reason": "stop"}]})


if Path("/run/fake/hold-start").exists():
    sys.exit("no VRAM")
ThreadingHTTPServer(("127.0.0.1", int(port)), Handler).serve_forever()
