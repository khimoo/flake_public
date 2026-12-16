import ctypes
import json
import os
import select
import signal
import socket
import subprocess
import sys
from collections import OrderedDict
from contextlib import ExitStack
from pathlib import Path
from time import monotonic


libc = ctypes.CDLL(None, use_errno=True)
PR_SET_PDEATHSIG = 1
PR_SET_CHILD_SUBREAPER = 36


def address():
    return os.path.join(os.environ["XDG_RUNTIME_DIR"], "gpu-queue.sock")


def run(command, retry):
    with socket.socket(socket.AF_UNIX) as client:
        client.connect(address())
        request = json.dumps([command, os.getcwd(), dict(os.environ), retry]).encode() + b"\n"
        sent = socket.send_fds(client, [request], [0, 1, 2])
        client.sendall(request[sent:])
        with client.makefile("rb") as reply:
            return int(reply.readline() or 125)


def spawn(command, **kwargs):
    parent = os.getpid()

    def die_with_parent():
        if libc.prctl(PR_SET_PDEATHSIG, signal.SIGKILL, 0, 0, 0) or os.getppid() != parent:
            os._exit(125)

    return subprocess.Popen(command, start_new_session=True, preexec_fn=die_with_parent, **kwargs)


def terminate(proc):
    if proc is None:
        return
    try:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout=2)
    except (ProcessLookupError, subprocess.TimeoutExpired):
        pass
    if proc.poll() is None:
        proc.kill()
    proc.wait()
    # Children can change session. As the sole workload's subreaper, wait for
    # each generation of orphans before starting another GPU process.
    children = Path(f"/proc/self/task/{os.getpid()}/children")
    while True:
        pids = children.read_text().split()
        if not pids:
            return
        for child in map(int, pids):
            try:
                os.kill(child, signal.SIGKILL)
                os.waitpid(child, 0)
            except (ChildProcessError, ProcessLookupError):
                pass


class Queue:
    def __init__(self, server, active, idle):
        self.server = server
        self.active = active
        self.idle = idle
        self.warm = None
        self.expires = 0
        self.pending = OrderedDict()

    def receive(self, listener):
        client, _ = listener.accept()
        client.setblocking(False)
        self.pending[client.fileno()] = client

    def wait(self, listener, client, seconds):
        poll = select.poll()
        poll.register(listener, select.POLLIN)
        poll.register(client, select.POLLIN)
        for fd in self.pending:
            poll.register(fd, select.POLLRDHUP)
        deadline = monotonic() + seconds
        while True:
            events = dict(poll.poll(max(0, (deadline - monotonic()) * 1000)))
            for fd in events.keys() & self.pending.keys():
                poll.unregister(fd)
                self.pending.pop(fd).close()
            if listener.fileno() in events:
                self.receive(listener)
                poll.register(next(reversed(self.pending)), select.POLLRDHUP)
            if client.fileno() in events:
                return True
            if monotonic() >= deadline:
                return False

    def cool(self):
        terminate(self.warm)
        self.warm = None

    def translate(self, listener, client):
        if not self.server:
            return
        if self.warm is None or self.warm.poll() is not None:
            self.cool()
            self.warm = spawn(self.server)
        answer = b""
        try:
            client.sendall(b"ready\n")
            deadline = monotonic() + 900
            while self.warm.poll() is None and monotonic() < deadline:
                if self.wait(listener, client, 0.2):
                    data = client.recv(5)
                    if not data:
                        break
                    answer += data
                    if answer == b"done\n":
                        self.expires = monotonic() + self.idle
                        return
                    if not b"done\n".startswith(answer):
                        break
        finally:
            if answer != b"done\n":
                self.cool()

    def batch(self, listener, client, request, fds):
        command, cwd, env, retry = json.loads(request)
        self.cool()
        while True:
            while self.active():
                if self.wait(listener, client, 0.2):
                    return
            proc = spawn(command, cwd=cwd, env=env, stdin=fds[0], stdout=fds[1], stderr=fds[2])
            deadline = monotonic() + 1800
            try:
                while proc.poll() is None:
                    if self.wait(listener, client, 0.2):
                        return
                    if monotonic() >= deadline:
                        client.sendall(b"124\n")
                        return
                    if self.active() and proc.poll() is None:
                        break
                else:
                    code = proc.returncode
                    client.sendall(f"{code if code >= 0 else 128-code}\n".encode())
                    return
            finally:
                terminate(proc)
            if not retry:
                client.sendall(b"143\n")
                return

    def handle(self, listener, client):
        if not self.wait(listener, client, 0.25):
            return
        data, fds, *_ = socket.recv_fds(client, 65536, 3)
        with ExitStack() as stack:
            for fd in fds:
                stack.callback(os.close, fd)
            deadline = monotonic() + 1
            while data and not data.endswith(b"\n") and len(data) < 2**21:
                if monotonic() > deadline or not self.wait(listener, client, 0.2):
                    return
                part = client.recv(65536)
                if not part:
                    return
                data += part
            if not data or self.wait(listener, client, 0):
                return
            if data == b"plamo\n":
                while self.active():
                    self.cool()
                    if self.wait(listener, client, 0.2):
                        return
                self.translate(listener, client)
            elif len(fds) == 3:
                self.batch(listener, client, data, fds)

    def serve(self, listener):
        try:
            while True:
                if self.warm and (monotonic() >= self.expires or self.active()):
                    self.cool()
                if not self.pending:
                    if select.select([listener], [], [], 0.2 if self.warm else None)[0]:
                        self.receive(listener)
                    continue
                _, client = self.pending.popitem(last=False)
                with client:
                    try:
                        self.handle(listener, client)
                    except (OSError, ValueError, TypeError) as error:
                        print("gpu-queue:", type(error).__name__, file=sys.stderr)
        finally:
            self.cool()


def serve(server, active, idle=45):
    if libc.prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0):
        raise OSError(ctypes.get_errno(), "cannot supervise GPU descendants")
    with socket.socket(socket.AF_UNIX) as listener, socket.socket(socket.AF_UNIX) as owner:
        owner.bind(b"\0" + os.fsencode(address()))
        path = Path(address())
        if path.exists():
            with socket.socket(socket.AF_UNIX) as probe:
                try:
                    probe.connect(address())
                except ConnectionRefusedError:
                    path.unlink()
                else:
                    raise SystemExit("gpu-queue already running")
        listener.bind(address())
        listener.listen(socket.SOMAXCONN)
        Queue(server, active, idle).serve(listener)


if __name__ == "__main__":
    match sys.argv[1:]:
        case ["daemon", *server]:
            import foreground
            serve(server, foreground.active)
        case ["run" | "batch" as mode, command, *args]:
            sys.exit(run([command, *args], mode == "batch"))
        case _:
            sys.exit("usage: gpu-queue (run|batch) COMMAND [ARGS...]")
