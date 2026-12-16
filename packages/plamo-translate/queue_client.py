"""Client for the GPU queue and its lease-scoped llama-server."""

from contextlib import closing, contextmanager
from http.client import HTTPConnection, HTTPException
import json
import os
from pathlib import Path
import socket
import time

_SERVER_HOST = "127.0.0.1"
_SERVER_PORT = 18080
_READY = b"ready\n"


class TranslationError(RuntimeError):
    pass


class HttpStatusError(TranslationError):
    def __init__(self, status: int):
        self.status = status
        super().__init__(f"PLaMo HTTP status {status}")


def request_json(method: str, path: str, timeout: float, payload: dict | None = None):
    body = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {} if body is None else {"Content-Type": "application/json"}
    with closing(HTTPConnection(_SERVER_HOST, _SERVER_PORT, timeout=timeout)) as conn:
        conn.request(method, path, body=body, headers=headers)
        with conn.getresponse() as response:
            if response.status != 200:
                raise HttpStatusError(response.status)
            return json.load(response)


def _wait_for_health(timeout: float) -> None:
    deadline = time.monotonic() + timeout
    while (remaining := deadline - time.monotonic()) > 0:
        try:
            health = request_json("GET", "/health", min(1.5, remaining))
            if isinstance(health, dict) and health.get("status") == "ok":
                return
        except (OSError, HTTPException, TranslationError, ValueError):
            pass
        time.sleep(min(0.25, max(0, deadline - time.monotonic())))
    raise TranslationError("PLaMo server did not become healthy before the startup timeout")


@contextmanager
def translation_lease(startup_timeout: float):
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime_dir:
        raise TranslationError("XDG_RUNTIME_DIR is required to reach the GPU queue")
    path = Path(runtime_dir) / "gpu-queue.sock"
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as lease:
        lease.settimeout(None)
        lease.connect(str(path))
        lease.sendall(b"plamo\n")
        with lease.makefile("rb") as replies:
            if replies.readline(len(_READY) + 1) != _READY:
                raise TranslationError("GPU queue closed or refused the PLaMo lease")
        lease.settimeout(1.5)
        _wait_for_health(startup_timeout)
        yield
        lease.sendall(b"done\n")
