"""The public port of PolyStrata: an inference request waits for the GPU as a call of gpu-queue.

    gate.py serve PORT ENGINE_PORT GPU_QUEUE MODEL=TASK...
    gate.py forward ENGINE_PORT

`serve` keeps the request in a file and starts `gpu-queue run TASK` with that file as stdin and the connection as stdout.
TASK runs `forward`, which passes the request to PolyStrata and the answer to the connection. So the ticket lasts as long as
the answer, and an answer survives a restart of `serve`.

A client keeps its sending side open until it has the answer. When it closes that side, it counts as gone: the kernel reports
both in the same way.
"""

import contextlib
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import select
import signal
import socket
import subprocess
import sys

INFERENCE = {"/v1/chat/completions", "/v1/messages", "/v1/responses"}
# These neither load a model nor compute. Everything else that PolyStrata does on POST could use the GPU without a ticket.
WITHOUT_TICKET = {"/unload", "/v1/messages/count_tokens"}
# RFC 9110, 7.6.1.
HOP_BY_HOP = {"connection", "keep-alive", "proxy-connection", "te", "trailer", "transfer-encoding", "upgrade"}
BODY_LIMIT = 256 << 20
PEER_STALL_S = 120
ADMISSION_S = 30
# The cgroup that `gpu-queue run` makes for its call.
CALL_SCOPE = re.compile(r"^0::(/.*/gpu-queue-[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\.scope)$", re.MULTILINE)


def stop(call: subprocess.Popen, process: int) -> None:
    """Stop the call, and the probe or the release that it waits for: what is left of a call keeps its place in the queue."""
    signal.pidfd_send_signal(process, signal.SIGTERM)
    # It enters its scope some time after its start, so the scope is certain only after its end. Popen has not reaped it yet,
    # so its number and its cgroup cannot be those of another process.
    os.waitid(os.P_PIDFD, process, os.WEXITED | os.WNOWAIT)
    if scope := CALL_SCOPE.search(Path(f"/proc/{call.pid}/cgroup").read_text()):
        # An empty scope can disappear at any moment.
        with contextlib.suppress(OSError):
            Path(f"/sys/fs/cgroup{scope[1]}/cgroup.kill").write_text("1")


class Refused(Exception):
    def __init__(self, status: int, message: str, code: str | None = None):
        self.status, self.message, self.code = status, message, code


def answer(status: int, message: str, code: str | None = None) -> bytes:
    body = json.dumps({"error": {"type": "invalid_request_error" if status < 500 else "server_error",
                                 "message": message, "code": code}}).encode()
    retry = "Retry-After: 15\r\n" if status == 503 else ""
    return (f"HTTP/1.1 {status} {http.client.responses[status]}\r\nContent-Type: application/json\r\n"
            f"Content-Length: {len(body)}\r\n{retry}Connection: close\r\n\r\n").encode() + body


def admitted(engine: socket.socket) -> bytes:
    """Return nothing when PolyStrata has reserved the request and waits for its body, else the start of its answer."""
    head = b""
    while b"\r\n\r\n" not in head:
        if len(head) > 1 << 16 or not (part := engine.recv(1 << 16)):
            raise ConnectionError("PolyStrata sent no answer")
        head += part
    status, *fields = head.split(b"\r\n\r\n")[0].split(b"\r\n")
    if status.split(b" ")[1:2] != [b"100"]:
        return head
    if b"X-PolyStrata-Reserved: 1" not in fields:
        raise ConnectionError("PolyStrata did not reserve the request")
    return b""


def exchange(request, client: socket.socket, engine_port: int, confirm: bool) -> None:
    """Send the request to PolyStrata, and pass its answer on until it closes the connection or the client leaves."""
    answered = False
    try:
        with socket.create_connection(("127.0.0.1", engine_port), timeout=ADMISSION_S) as engine:
            if confirm:
                head, _, body = request.read().partition(b"\r\n\r\n")
                engine.sendall(head + b"\r\n\r\n")
                # After the body, PolyStrata computes even if this process is gone. It must know before that the request counts
                # as running, because the next task starts when no request does.
                if refusal := admitted(engine):
                    # Without an end of the request, PolyStrata waits for the body before it closes the connection.
                    with contextlib.suppress(OSError):
                        engine.shutdown(socket.SHUT_WR)
                    answered = True
                    client.sendall(refusal)
                else:
                    engine.sendall(body)
            else:
                engine.sendall(request.read())
            engine.settimeout(None)
            poll = select.poll()
            poll.register(engine, select.POLLIN)
            poll.register(client, select.POLLRDHUP)
            while True:
                if client.fileno() in dict(poll.poll()):
                    return
                if not (part := engine.recv(1 << 16)):
                    break
                answered = True
                client.sendall(part)
    except OSError as error:
        print(f"polystrata-gate: {error}", file=sys.stderr)
    if not answered:
        with contextlib.suppress(OSError):
            client.sendall(answer(502, "PolyStrata did not answer"))


def forward(engine_port: int) -> None:
    client = socket.socket(fileno=os.dup(1))
    # A client that stops reading must not keep the ticket.
    client.settimeout(PEER_STALL_S)
    left = select.poll()
    left.register(client, select.POLLRDHUP)
    if not left.poll(0):
        exchange(sys.stdin.buffer, client, engine_port, confirm=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = PEER_STALL_S
    server: "Gate"

    def handle(self):
        with contextlib.suppress(ConnectionError):
            super().handle()

    def do_GET(self):
        self.respond(self.pass_on)

    do_OPTIONS = do_GET

    def do_POST(self):
        path = self.path.split("?")[0].rstrip("/")
        self.respond(self.infer if path in INFERENCE else self.pass_on if path in WITHOUT_TICKET else self.unknown)

    def respond(self, handle) -> None:
        # One connection carries one request, because the connection belongs to the task until its end.
        self.close_connection = True
        try:
            if self.request_version != "HTTP/1.1":
                raise Refused(505, "send HTTP/1.1")
            handle(self.body())
        except Refused as error:
            self.wfile.write(answer(error.status, error.message, error.code))

    def unknown(self, body: bytes) -> None:
        raise Refused(404, f"POST {self.path} is not available on this port")

    def pass_on(self, body: bytes) -> None:
        with self.request_file(body, []) as request:
            exchange(request, self.connection, self.server.engine_port, confirm=False)

    def infer(self, body: bytes) -> None:
        try:
            model = json.loads(body)["model"]
        except (ValueError, TypeError, KeyError):
            raise Refused(400, "send a JSON object that names a model") from None
        if not isinstance(model, str) or (task := self.server.tasks.get(model)) is None:
            raise Refused(404, f"model {model!r} not found", "model_not_found")
        if self.refused_by_engine():
            return
        with self.request_file(body, ["Expect: 100-continue"]) as request:
            with subprocess.Popen([self.server.gpu_queue, "run", task], stdin=request, stdout=self.connection) as call:
                self.wait(call)
            # The file has one position, which the task moves when it reads the request.
            if request.tell() == 0:
                raise Refused(503, "the request did not get the GPU")

    def wait(self, call: subprocess.Popen) -> None:
        ended = os.pidfd_open(call.pid)
        try:
            poll = select.poll()
            poll.register(ended, select.POLLIN)
            poll.register(self.connection, select.POLLRDHUP)
            if ended not in dict(poll.poll()):
                stop(call, ended)
        finally:
            os.close(ended)

    def refused_by_engine(self) -> bool:
        """Pass on the refusal of a foreign Host or Origin now, not after the wait for the GPU."""
        engine = http.client.HTTPConnection("127.0.0.1", self.server.engine_port, timeout=ADMISSION_S)
        try:
            engine.putrequest("GET", "/v1/models", skip_host=True, skip_accept_encoding=True)
            for name, value in self.fields():
                if name.lower() in ("host", "origin"):
                    engine.putheader(name, value.encode("latin-1"))
            engine.endheaders()
            response = engine.getresponse()
            body = response.read()
        except (OSError, http.client.HTTPException):
            raise Refused(502, "PolyStrata does not run") from None
        finally:
            engine.close()
        if response.status == 200:
            return False
        self.wfile.write(f"HTTP/1.1 {response.status} {response.reason}\r\n"
                         f"Content-Type: {response.getheader('Content-Type', 'application/json')}\r\n"
                         f"Content-Length: {len(body)}\r\nConnection: close\r\n\r\n".encode("latin-1") + body)
        return True

    def fields(self) -> list[tuple[str, str]]:
        """The header fields for PolyStrata, which decides by Host and Origin who may use it."""
        named = {token.strip().lower() for value in self.headers.get_all("Connection", []) for token in value.split(",")}
        dropped = HOP_BY_HOP | named - {"host", "origin"} | {"content-length", "expect"}
        kept = [(name, value) for name, value in self.headers.items()
                if name.lower() not in dropped and not name.lower().startswith("x-polystrata-")]
        if self.headers.defects or any("\r" in value or "\n" in value for _, value in kept):
            raise Refused(400, "malformed header")
        return kept

    def request_file(self, body: bytes, more: list[str]):
        lines = [f"{self.command} {self.path} HTTP/1.1", *(f"{name}: {value}" for name, value in self.fields()),
                 f"Content-Length: {len(body)}", *more, "Connection: close"]
        file = os.fdopen(os.memfd_create("request"), "w+b", buffering=0)
        with memoryview("\r\n".join(lines).encode("latin-1") + b"\r\n\r\n" + body) as data:
            written = 0
            while written < len(data):
                written += file.write(data[written:])
        file.seek(0)
        return file

    def body(self) -> bytes:
        encodings = self.headers.get_all("Transfer-Encoding", [])
        lengths = {length.strip() for value in self.headers.get_all("Content-Length", []) for length in value.split(",")}
        if encodings:
            if lengths or [encoding.strip().lower() for encoding in encodings] != ["chunked"]:
                raise Refused(400, "malformed Transfer-Encoding")
            return self.chunked()
        if not lengths:
            return b""
        length = lengths.pop()
        if lengths or not (length.isascii() and length.isdigit()):
            raise Refused(400, "malformed Content-Length")
        return self.read(int(length))

    def chunked(self) -> bytes:
        parts, total = [], 0
        while True:
            try:
                length = int(self.rfile.readline(1025).split(b";")[0], 16)
            except ValueError:
                length = -1
            if length < 0:
                raise Refused(400, "malformed chunk")
            if length == 0:
                break
            total += length
            if total > BODY_LIMIT:
                raise Refused(413, "the request body is too large")
            parts.append(self.read(length))
            if self.rfile.read(2) != b"\r\n":
                raise Refused(400, "malformed chunk")
        while (trailer := self.rfile.readline(8193)) != b"\r\n":
            if not trailer.endswith(b"\r\n"):
                raise Refused(400, "malformed trailer")
        return b"".join(parts)

    def read(self, length: int) -> bytes:
        if length > BODY_LIMIT:
            raise Refused(413, "the request body is too large")
        data = self.rfile.read(length)
        if len(data) != length:
            raise Refused(400, "the request body ended early")
        return data

    def log_message(self, format, *args):
        pass


class Gate(ThreadingHTTPServer):
    request_queue_size = 128

    def __init__(self, port: int, engine_port: int, gpu_queue: str, tasks: dict[str, str]):
        self.engine_port, self.gpu_queue, self.tasks = engine_port, gpu_queue, tasks
        super().__init__(("127.0.0.1", port), Handler)


if __name__ == "__main__":
    match sys.argv[1:]:
        case ["serve", port, engine_port, gpu_queue, *tasks]:
            Gate(int(port), int(engine_port), gpu_queue, dict(task.split("=", 1) for task in tasks)).serve_forever()
        case ["forward", engine_port]:
            forward(int(engine_port))
        case _:
            sys.exit(__doc__)
