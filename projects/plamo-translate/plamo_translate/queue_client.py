"""Choose the llama-server for a translation: the leased one on the GPU, or else the one on the CPU."""

from collections.abc import Mapping
from contextlib import ExitStack, closing, contextmanager
from dataclasses import dataclass
from http.client import HTTPConnection, HTTPException
import json
import logging
import os
from pathlib import Path
import socket
import time
from typing import Any

_HOST = "127.0.0.1"
_GPU_PORT = 18080
_CPU_PORT = 18081
_READY = b"ready\n"

logger = logging.getLogger(__name__)


class TranslationError(RuntimeError):
    pass


class HttpStatusError(TranslationError):
    def __init__(self, status: int):
        self.status = status
        super().__init__(f"PLaMo HTTP status {status}")


def request_json(port: int, method: str, path: str, timeout: float, payload: dict | None = None):
    body = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {} if body is None else {"Content-Type": "application/json"}
    with closing(HTTPConnection(_HOST, port, timeout=timeout)) as conn:
        conn.request(method, path, body=body, headers=headers)
        with conn.getresponse() as response:
            if response.status != 200:
                raise HttpStatusError(response.status)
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
    request_timeout: float


@contextmanager
def _gpu_lease(wait: float, startup_timeout: float):
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime_dir:
        raise TranslationError("XDG_RUNTIME_DIR is required to reach the GPU queue")
    path = Path(runtime_dir) / "gpu-queue.sock"
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as lease:
        lease.settimeout(wait)
        lease.connect(str(path))
        lease.sendall(b"lease\n")
        with lease.makefile("rb") as replies:
            if replies.readline(len(_READY) + 1) != _READY:
                raise TranslationError("GPU queue closed or refused the lease")
        lease.settimeout(1.5)
        _wait_for_health(_GPU_PORT, startup_timeout)
        yield
        lease.sendall(b"done\n")


@contextmanager
def translation_lease(cfg: Mapping[str, Any]):
    startup_timeout = cfg["startup_timeout_seconds"]
    with ExitStack() as stack:
        try:
            stack.enter_context(_gpu_lease(cfg["gpu_wait_seconds"], startup_timeout))
            server = Server(_GPU_PORT, cfg["request_timeout_seconds"])
        except (OSError, TranslationError) as reason:
            logger.info("Translating on the CPU because the GPU is unavailable: %s", reason)
            _wait_for_health(_CPU_PORT, startup_timeout)
            server = Server(_CPU_PORT, cfg["cpu_request_timeout_seconds"])
        yield server
