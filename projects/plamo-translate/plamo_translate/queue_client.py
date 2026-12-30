"""Choose the llama-server for a translation: one on the GPU for this translation, or else the one on the CPU."""

from contextlib import ExitStack, closing, contextmanager
from dataclasses import dataclass
from http.client import HTTPConnection, HTTPException
import json
import logging
import select
import subprocess
import time

# The package replaces these four with its arguments.
GPU_QUEUE = "gpu-queue"
_GPU_TASK = "plamo-8b"
_GPU_PORT = 18080
_CPU_PORT = 18081
_HOST = "127.0.0.1"
_STARTED = b"started\n"
# The exit status of `gpu-queue try` when the task cannot start now.
_BUSY = 75
# gpu-queue answers within the 10 seconds that it gives to a VRAM probe. If the wait ended earlier, the probe would stay in the
# queue without its caller.
_GPU_WAIT = 12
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
    """Return the JSON that the server answers. Every other outcome is a TranslationError."""
    body = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {} if body is None else {"Content-Type": "application/json"}
    try:
        with closing(HTTPConnection(_HOST, port, timeout=timeout)) as conn:
            conn.request(method, path, body=body, headers=headers)
            with conn.getresponse() as response:
                if response.status != 200:
                    raise TranslationError(f"PLaMo HTTP status {response.status}")
                return json.load(response)
    except (OSError, HTTPException, ValueError) as error:
        raise TranslationError(f"PLaMo did not answer {path}: {error!r}") from error


def _wait_for_health(port: int, timeout: float, task: subprocess.Popen | None = None) -> None:
    deadline = time.monotonic() + timeout
    while (remaining := deadline - time.monotonic()) > 0:
        if task and task.poll() is not None:
            raise TranslationError("PLaMo server ended during its start")
        try:
            health = request_json(port, "GET", "/health", min(1.5, remaining))
            if isinstance(health, dict) and health.get("status") == "ok":
                return
        except TranslationError:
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
    on_cpu: bool


@contextmanager
def _gpu_server():
    """Run the server as a task of the GPU queue, if it can start now. The task ends when its stdin closes."""
    pipe = subprocess.PIPE
    # Unbuffered, so that select sees everything that is not read yet.
    with subprocess.Popen([GPU_QUEUE, "try", _GPU_TASK], stdin=pipe, stdout=pipe, stderr=pipe, bufsize=0) as task:
        try:
            # The exit status alone does not tell whether the task started: the task can end with 75 too.
            if not select.select([task.stdout], [], [], _GPU_WAIT)[0]:
                task.terminate()
                raise TranslationError("the GPU queue did not answer in time")
            if task.stdout.readline() != _STARTED:
                message = task.stderr.read().decode(errors="replace").strip()
                if task.wait() != _BUSY:
                    logger.warning("The GPU queue refused %s: %s", _GPU_TASK, message)
                raise TranslationError(message or "the GPU is in use")
            _wait_for_health(_GPU_PORT, _STARTUP_TIMEOUT, task)
            yield
        finally:
            task.stdin.close()


def _server(port: int, timeout: float, context_tokens: int, on_cpu: bool) -> Server:
    match request_json(port, "GET", "/props", 5):
        case {"default_generation_settings": {"n_ctx": int(size)}} if size > 0 and not isinstance(size, bool):
            return Server(port, timeout, size, context_tokens, on_cpu)
    raise TranslationError("PLaMo did not tell the size of its context")


@contextmanager
def translation_lease():
    with ExitStack() as stack:
        try:
            stack.enter_context(_gpu_server())
            server = _server(_GPU_PORT, _GPU_REQUEST_TIMEOUT, _GPU_CONTEXT_TOKENS, on_cpu=False)
        except (OSError, TranslationError) as reason:
            logger.info("Translating on the CPU because the GPU is unavailable: %s", reason)
            stack.close()
            _wait_for_health(_CPU_PORT, _STARTUP_TIMEOUT)
            server = _server(_CPU_PORT, _CPU_REQUEST_TIMEOUT, _CPU_CONTEXT_TOKENS, on_cpu=True)
        yield server
