"""Choose the llama-server for a translation: the leased one on the GPU, or else the one on the CPU."""

from contextlib import ExitStack, closing, contextmanager
from dataclasses import dataclass
from http.client import HTTPConnection, HTTPException
import json
import logging
import os
from pathlib import Path
import socket
import time

_HOST = "127.0.0.1"
_GPU_PORT = 18080
_CPU_PORT = 18081
_READY = b"ready\n"
_GPU_WAIT = 5
_STARTUP_TIMEOUT = 30
_GPU_REQUEST_TIMEOUT = 90
_CPU_REQUEST_TIMEOUT = 300
# Reading the context costs about 3 seconds on an RX 6600 and 5 seconds on a Threadripper 1950X. More would fit in memory.
_GPU_CONTEXT_TOKENS = 3000
_CPU_CONTEXT_TOKENS = 500

logger = logging.getLogger(__name__)


class TranslationError(RuntimeError):
    pass


def request_json(port: int, method: str, path: str, timeout: float, payload: dict | None = None):
    body = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {} if body is None else {"Content-Type": "application/json"}
    with closing(HTTPConnection(_HOST, port, timeout=timeout)) as conn:
        conn.request(method, path, body=body, headers=headers)
        with conn.getresponse() as response:
            if response.status != 200:
                raise TranslationError(f"PLaMo HTTP status {response.status}")
            return json.load(response)


def _wait_for_health(port: int, timeout: float) -> None:
    deadline = time.monotonic() + timeout
    while (remaining := deadline - time.monotonic()) > 0:
        try:
            health = request_json(port, "GET", "/health", min(1.5, remaining))
            if isinstance(health, dict) and health.get("status") == "ok":
                return
        except (OSError, HTTPException, TranslationError, ValueError):
            pass
        time.sleep(min(0.25, max(0, deadline - time.monotonic())))
    raise TranslationError("PLaMo server did not become healthy before the startup timeout")


@dataclass(frozen=True)
class Server:
    port: int
    timeout: float
    size: int
    """The tokens that a request and its reply can use together."""
    context_tokens: int
    """How much of the conversation to send along."""


@contextmanager
def _gpu_lease():
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime_dir:
        raise TranslationError("XDG_RUNTIME_DIR is required to reach the GPU queue")
    path = Path(runtime_dir) / "gpu-queue.sock"
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as lease:
        lease.settimeout(_GPU_WAIT)
        lease.connect(str(path))
        lease.sendall(b"lease\n")
        with lease.makefile("rb") as replies:
            if replies.readline(len(_READY) + 1) != _READY:
                raise TranslationError("GPU queue closed or refused the lease")
        lease.settimeout(1.5)
        _wait_for_health(_GPU_PORT, _STARTUP_TIMEOUT)
        yield
        lease.sendall(b"done\n")


def _server(port: int, timeout: float, context_tokens: int) -> Server:
    properties = request_json(port, "GET", "/props", 5)
    return Server(port, timeout, properties["default_generation_settings"]["n_ctx"], context_tokens)


@contextmanager
def translation_lease():
    with ExitStack() as stack:
        try:
            stack.enter_context(_gpu_lease())
            server = _server(_GPU_PORT, _GPU_REQUEST_TIMEOUT, _GPU_CONTEXT_TOKENS)
        except (OSError, TranslationError) as reason:
            logger.info("Translating on the CPU because the GPU is unavailable: %s", reason)
            _wait_for_health(_CPU_PORT, _STARTUP_TIMEOUT)
            server = _server(_CPU_PORT, _CPU_REQUEST_TIMEOUT, _CPU_CONTEXT_TOKENS)
        yield server
