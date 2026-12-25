"""Serve Muse Glimmer 1.5 on a Colab GPU with 24 GB or more. colab-glimmer.service sends this file to the runtime with `colab exec`.

Listens on 127.0.0.1 of the runtime only; the service reaches it through `colab ssh`. Prints READY once
requests are accepted, and releases the runtime after IDLE_MINUTES without one, so that it stops using
compute units even when the machine that started it is gone.
"""

import http.client
import json
import os
import subprocess
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

IDLE_MINUTES = 20
PORT = 18080  # Colab itself uses 8080. colab-glimmer.sh forwards to this port.
LLAMA_PORT = 18081
LLAMA_TAG = "b13602"
LLAMA_DIR = "/content/llama-bin"
MODEL_DIR = "/content/models"
MODEL_REPO = "meta-models/Muse-Glimmer-1.5-30B-GGUF"
MODEL_REVISION = "916bf4e6737f6e99751310a7d4c569f21da516aa"
MODEL = "Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf"
DRAFT = "dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf"
MMPROJ = "mmproj-Muse-Glimmer-1.5-30B-INT4.gguf"
HOP_BY_HOP = frozenset({"transfer-encoding", "connection", "keep-alive", "server", "date"})

started = time.monotonic()


def progress(message):
    print(f"[{time.monotonic() - started:.0f}s] {message}", flush=True)


def fetch_llama(asset):
    url = f"https://github.com/ggml-org/llama.cpp/releases/download/{LLAMA_TAG}/{asset}"
    command = f"set -o pipefail; curl -fsSL '{url}' | tar -xz --strip-components=1 -C '{LLAMA_DIR}'"
    subprocess.run(["bash", "-c", command], check=True)


def fetch_models():
    # One connection gets a quarter of the speed of 16 (2026-12-25).
    subprocess.run("apt-get -qq update && apt-get -qq install -y aria2", shell=True, check=True, capture_output=True)
    base = f"https://huggingface.co/{MODEL_REPO}/resolve/{MODEL_REVISION}"
    files = "".join(f"{base}/{name}\n  out={name}\n" for name in (MODEL, DRAFT, MMPROJ))
    options = ("-q", "-x", "16", "-s", "16", "-k", "1M", "-d", MODEL_DIR, "-i", "-")
    subprocess.run(["aria2c", *options], input=files, text=True, check=True)


def start_llama():
    os.makedirs(LLAMA_DIR, exist_ok=True)
    package = f"llama-{LLAMA_TAG}-bin-ubuntu-cuda-12.8-x64.tar.gz"
    progress("downloading llama.cpp and the model")
    with ThreadPoolExecutor() as pool:
        models = pool.submit(fetch_models)
        list(pool.map(fetch_llama, (package, f"cudart-{package}")))
        models.result()

    progress("loading the model onto the GPU")
    log_path = "/content/llama-server.log"
    command = [
        f"{LLAMA_DIR}/llama-server",
        *("--model", f"{MODEL_DIR}/{MODEL}", "--model-draft", f"{MODEL_DIR}/{DRAFT}"),
        *("--mmproj", f"{MODEL_DIR}/{MMPROJ}", "--no-mmproj-offload"),
        *("--alias", "muse-glimmer-1.5", "--host", "127.0.0.1", "--port", str(LLAMA_PORT)),
        *("--n-gpu-layers", "999", "--gpu-layers-draft", "all"),
        # The length that the router tells its clients (local_llm.nix).
        *("--ctx-size", "65536", "--parallel", "1"),
        *("--flash-attn", "on", "--cache-type-k", "q8_0", "--cache-type-v", "q8_0"),
        *("--spec-type", "draft-dflash2", "--spec-draft-n-max", "4"),
        *("--jinja", "--temp", "1.0", "--top-p", "0.95", "--top-k", "64"),
    ]
    env = {**os.environ, "LD_LIBRARY_PATH": f"{LLAMA_DIR}:{os.environ.get('LD_LIBRARY_PATH', '')}"}
    with open(log_path, "w") as log:
        llama = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT)
    deadline = time.monotonic() + 300
    while time.monotonic() < deadline and llama.poll() is None:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{LLAMA_PORT}/health", timeout=2):
                return llama
        except OSError:
            time.sleep(1)
    llama.kill()
    with open(log_path) as log:
        raise RuntimeError(f"llama-server did not start:\n{log.read()[-2000:]}")


class Activity:
    """The requests in flight, and when the last one ended."""

    def __init__(self):
        self.lock = threading.Lock()
        self.active = 0
        self.last = time.monotonic()

    def __enter__(self):
        with self.lock:
            self.active += 1

    def __exit__(self, *_):
        with self.lock:
            self.active -= 1
            self.last = time.monotonic()

    def idle_seconds(self):
        with self.lock:
            return 0 if self.active else time.monotonic() - self.last


activity = Activity()


class Proxy(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path != "/activity":
            return self.forward()
        body = json.dumps({"active_requests": activity.active}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        with activity:
            self.forward()

    def forward(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        headers = {k: v for k, v in self.headers.items() if k.lower() not in HOP_BY_HOP | {"host"}}
        upstream = http.client.HTTPConnection("127.0.0.1", LLAMA_PORT)
        # The end of the response is the end of the connection, so its body needs no framing.
        self.close_connection = True
        try:
            upstream.request(self.command, self.path, body=body, headers=headers)
            response = upstream.getresponse()
            self.send_response(response.status)
            for name, value in response.getheaders():
                if name.lower() not in HOP_BY_HOP:
                    self.send_header(name, value)
            self.send_header("Connection", "close")
            self.end_headers()
            while chunk := response.read1(8192):
                self.wfile.write(chunk)
        except (OSError, http.client.HTTPException) as e:
            progress(f"request broke off: {e!r}")
        finally:
            upstream.close()


def main():
    try:
        llama = start_llama()
        proxy = ThreadingHTTPServer(("127.0.0.1", PORT), Proxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        activity.last = time.monotonic()
        progress("serving")
        print("READY", flush=True)
        while llama.poll() is None and activity.idle_seconds() < IDLE_MINUTES * 60:
            time.sleep(2)
        progress("llama-server ended" if llama.poll() is not None else f"idle for {IDLE_MINUTES} minutes")
    finally:
        from google.colab import runtime

        runtime.unassign()


main()
