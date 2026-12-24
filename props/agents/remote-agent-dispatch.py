#!/usr/bin/env python3
"""Authenticated remote exec/file gateway over HTTPS (Tailscale Funnel) or CLI.

Security relies on the 1-hour HMAC-SHA256 Bearer token and Tailscale Funnel at the perimeter.
A token holder can run any command as the local user, so also read the signing key. The server
therefore runs only while a token is valid, and the key is thrown away when the last one expires.
Commands run as the local user with timeout, output-size caps, hmac.key protection, and audit logs.

Modes:
  --serve [--listen 127.0.0.1:8785]  Accept POST /dispatch with a Bearer token until the last token expires.
  --mint-token [--ttl 3600] [--raw]  Mint a 1-hour HMAC-SHA256 Bearer token and print Funnel URL + env vars.
  <subcommand> [args...]             Direct CLI invocation (also supports SSH_ORIGINAL_COMMAND).
"""
import argparse
import fcntl
import hashlib
import hmac
import io
import json
import os
import secrets
import selectors
import shlex
import signal
import subprocess
import sys
import tempfile
import time
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock, Thread


DEFAULT_LISTEN = "127.0.0.1:8785"
OUTPUT_LIMIT = 256 * 1024
WRITE_LIMIT = 512 * 1024
DEFAULT_CMD_TIMEOUT = 120
MAX_CMD_TIMEOUT = 600
AUDIT_LOCK = Lock()
ALLOWED_COMMANDS = ("exec", "sh", "read-file", "write-file")


def ensure_hmac_secret(state_dir: Path) -> bytes:
    state_dir.mkdir(parents=True, exist_ok=True)
    key_path = state_dir / "hmac.key"
    if not key_path.is_file():
        key_hex = secrets.token_hex(32)
        fd = os.open(str(key_path), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(key_hex + "\n")
    return key_path.read_text(encoding="utf-8").strip().encode("utf-8")


def mint_hmac_token(secret: bytes, ttl_seconds: int = 3600, now: int | None = None) -> tuple[str, int]:
    if ttl_seconds < 60 or ttl_seconds > 86400:
        raise ValueError("ttl_seconds must be between 60 and 86400")
    ts = int(time.time()) if now is None else int(now)
    exp = ts + int(ttl_seconds)
    msg = str(exp).encode("ascii")
    sig = hmac.new(secret, msg, hashlib.sha256).hexdigest()
    return f"{exp}.{sig}", exp


@contextmanager
def session_lock(state_dir: Path):
    state_dir.mkdir(parents=True, exist_ok=True)
    with open(state_dir / "session.lock", "w", encoding="utf-8") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        yield


def read_deadline(state_dir: Path) -> int:
    """When the last token expires (Unix time); 0 when no session is open."""
    try:
        return int((state_dir / "deadline").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return 0


def open_session(state_dir: Path, ttl_seconds: int, now: int | None = None) -> tuple[str, int]:
    """Mint a token. An expired session starts over with a new key; an open one is extended."""
    ts = int(time.time()) if now is None else int(now)
    with session_lock(state_dir):
        deadline = read_deadline(state_dir)
        if deadline < ts:
            (state_dir / "hmac.key").unlink(missing_ok=True)
        token, exp = mint_hmac_token(ensure_hmac_secret(state_dir), ttl_seconds=ttl_seconds, now=ts)
        (state_dir / "deadline").write_text(f"{max(deadline, exp)}\n", encoding="utf-8")
    return token, exp


def close_expired_session(state_dir: Path, now: int | None = None) -> bool:
    """Throw the key away once the last token has expired. True when no session is open."""
    ts = int(time.time()) if now is None else int(now)
    with session_lock(state_dir):
        if read_deadline(state_dir) >= ts:
            return False
        (state_dir / "hmac.key").unlink(missing_ok=True)
        (state_dir / "deadline").unlink(missing_ok=True)
        return True


def verify_hmac_token(secret: bytes, token: str, now: int | None = None) -> bool:
    parts = token.strip().split(".")
    if len(parts) != 2:
        return False
    exp_str, sig = parts
    if not exp_str.isdigit():
        return False
    exp = int(exp_str)
    ts = int(time.time()) if now is None else int(now)
    if ts > exp:
        return False
    expected = hmac.new(secret, exp_str.encode("ascii"), hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, sig)


def detect_funnel_url(tailscale_bin: str = "tailscale") -> str:
    try:
        out = subprocess.check_output([tailscale_bin, "status", "--json"], text=True, timeout=5)
        dns = json.loads(out).get("Self", {}).get("DNSName", "").rstrip(".")
        if dns:
            return f"https://{dns}"
    except Exception:
        pass
    return "https://<host>.<tailnet>.ts.net"


def resolve_user_path(raw: str, repo_root: Path, state_dir: Path) -> Path:
    if not raw or "\0" in raw:
        raise ValueError("invalid path")
    expanded = Path(os.path.expanduser(raw))
    target = expanded if expanded.is_absolute() else (repo_root / expanded)
    resolved = target.resolve()
    hmac_key = (state_dir / "hmac.key").resolve()
    if resolved == hmac_key:
        raise ValueError("access to hmac.key is blocked")
    return resolved


def resolve_cwd(raw: str | None, repo_root: Path) -> Path:
    if raw is None:
        return repo_root if repo_root.is_dir() else Path.home()
    if not raw or "\0" in raw:
        raise ValueError("invalid cwd")
    if "/" not in raw and not raw.startswith("~") and raw not in (".", ".."):
        repo_candidate = repo_root / raw
        if repo_candidate.is_dir():
            return repo_candidate.resolve()
    expanded = Path(os.path.expanduser(raw))
    candidate = expanded if expanded.is_absolute() else (repo_root / expanded)
    resolved = candidate.resolve()
    if not resolved.is_dir():
        raise ValueError(f"cwd is not a directory: {raw!r}")
    return resolved


def read_lines_bounded(path: Path, bounds: list[str]) -> dict:
    start = int(bounds[0]) if bounds else 1
    end = int(bounds[1]) if len(bounds) == 2 else None
    if start < 1 or (end is not None and end < start):
        raise ValueError("invalid line range")

    selected: list[str] = []
    byte_count = 0
    total_lines = 0
    last_included = start - 1
    truncated = False

    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for lineno, line in enumerate(fh, start=1):
            total_lines = lineno
            if lineno < start:
                continue
            if end is not None and lineno > end:
                continue
            encoded_len = len(line.encode("utf-8"))
            if byte_count + encoded_len > OUTPUT_LIMIT:
                truncated = True
                break
            selected.append(line)
            byte_count += encoded_len
            last_included = lineno

    return {
        "path": str(path),
        "start_line": start,
        "end_line": last_included if selected else min(total_lines, start - 1),
        "total_lines": total_lines,
        "truncated": truncated,
        "content": "".join(selected),
    }


def write_user_file(path: Path, content: str) -> dict:
    data = content.encode("utf-8")
    if len(data) > WRITE_LIMIT:
        raise ValueError(f"content exceeds {WRITE_LIMIT // 1024} KiB")
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".remote-write-", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(data)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise
    return {"path": str(path), "bytes": len(data)}


def spawn_detached(state_dir: Path, argv: list[str], cwd: Path, env: dict[str, str]) -> dict:
    job_id = f"{time.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:8]}"
    job_dir = state_dir / "jobs" / job_id
    job_dir.mkdir(parents=True, exist_ok=True)

    log_path = job_dir / "output.log"
    exit_path = job_dir / "exit_code"
    runner_path = job_dir / "run.sh"

    quoted_cmd = " ".join(shlex.quote(c) for c in argv)
    runner_script = (
        "#!/usr/bin/env bash\n"
        "set +e\n"
        f"cd {shlex.quote(str(cwd))}\n"
        f"{quoted_cmd} > {shlex.quote(str(log_path))} 2>&1\n"
        "rc=$?\n"
        f"printf '%s\\n' \"$rc\" > {shlex.quote(str(exit_path))}\n"
        "exit 0\n"
    )
    runner_path.write_text(runner_script, encoding="utf-8")
    os.chmod(runner_path, 0o700)

    proc = subprocess.Popen(
        ["bash", str(runner_path)],
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {
        "job_id": job_id,
        "pid": proc.pid,
        "cwd": str(cwd),
        "log_path": str(log_path),
        "exit_code_path": str(exit_path),
        "started_at": datetime.now(UTC).isoformat(),
    }


def run_command(
    argv: list[str],
    cwd: Path,
    env: dict[str, str],
    timeout: int = DEFAULT_CMD_TIMEOUT,
    output_limit: int | None = None,
) -> dict:
    limit = OUTPUT_LIMIT if output_limit is None else output_limit
    deadline = time.monotonic() + timeout
    with subprocess.Popen(
        argv,
        cwd=cwd,
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    ) as proc, selectors.DefaultSelector() as selector:
        selector.register(proc.stdout, selectors.EVENT_READ)
        output = bytearray()
        truncated = False
        try:
            while selector.get_map():
                ready = selector.select(max(0, deadline - time.monotonic()))
                if not ready:
                    raise TimeoutError(f"command timed out after {timeout}s")
                for key, _ in ready:
                    chunk = os.read(key.fd, 8192)
                    if not chunk:
                        selector.unregister(key.fileobj)
                    else:
                        remaining = limit - len(output)
                        if remaining > 0:
                            output.extend(chunk[:remaining])
                        if len(chunk) > remaining:
                            truncated = True
                            selector.unregister(key.fileobj)
                            break
                if truncated:
                    break
            if truncated:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                code = proc.wait(timeout=5)
            else:
                code = proc.wait(timeout=max(0, deadline - time.monotonic()))
        finally:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
    return {
        "exit_code": code,
        "output": output.decode("utf-8", errors="replace"),
        "truncated": truncated,
    }


def parse_exec_args(args: list[str], shell_mode: bool) -> tuple[str | None, int, bool, list[str]]:
    if any("\0" in arg for arg in args):
        raise ValueError("command arguments cannot contain NUL")
    cwd = None
    timeout = DEFAULT_CMD_TIMEOUT
    detach = False
    index = 0
    while index < len(args) and args[index].startswith("-"):
        flag = args[index]
        index += 1
        if flag == "--":
            break
        if flag == "--detach":
            detach = True
        elif flag in ("--cwd", "--timeout"):
            if index == len(args) or not args[index]:
                raise ValueError(f"{flag} requires a value")
            value = args[index]
            index += 1
            if flag == "--cwd":
                cwd = value
            else:
                try:
                    timeout = int(value)
                except ValueError as exc:
                    raise ValueError(f"invalid --timeout: {value!r}") from exc
                if not (1 <= timeout <= MAX_CMD_TIMEOUT):
                    raise ValueError(f"--timeout must be between 1 and {MAX_CMD_TIMEOUT}")
        else:
            index -= 1
            break

    rest = args[index:]
    if not rest:
        usage = (
            "usage: sh [--cwd DIR] [--timeout SEC] [--detach] [--] <command>"
            if shell_mode
            else "usage: exec [--cwd DIR] [--timeout SEC] [--detach] [--] <cmd> [args...]"
        )
        raise ValueError(usage)
    if shell_mode:
        return cwd, timeout, detach, ["bash", "-lc", " ".join(rest)]
    return cwd, timeout, detach, rest


def append_audit_log(state_dir: Path, argv: list[str], exit_code: int) -> None:
    if not argv:
        return
    cmd = argv[0]
    if cmd == "write-file" and len(argv) >= 2:
        preview = [argv[1], f"<{len(argv[2]) if len(argv) >= 3 else 0} chars>"]
    else:
        preview = [arg[:200] for arg in argv[1:8]]
    entry = {
        "ts": datetime.now(UTC).isoformat(),
        "cmd": cmd,
        "args": preview,
        "exit_code": exit_code,
    }
    try:
        with AUDIT_LOCK:
            state_dir.mkdir(parents=True, exist_ok=True)
            with open(state_dir / "audit.jsonl", "a", encoding="utf-8") as fh:
                fh.write(json.dumps(entry, ensure_ascii=False) + "\n")
    except OSError:
        pass


def dispatch(argv: list[str], env: dict[str, str], out=None) -> int:
    out = sys.stdout if out is None else out
    emit = partial(print, file=out)
    if not argv:
        emit(json.dumps({"error": "missing command", "allowed": list(ALLOWED_COMMANDS)}))
        return 2

    repo_root = Path(env.get("REMOTE_AGENT_REPO_ROOT", str(Path.home() / "sagyo")))
    state_dir = Path(env.get("REMOTE_AGENT_STATE_DIR", str(Path.home() / ".local/state/remote-agent-dispatch")))

    cmd = argv[0]
    rc = 1
    try:
        if cmd in ("exec", "sh"):
            cwd_arg, timeout, detach, cmd_argv = parse_exec_args(argv[1:], shell_mode=(cmd == "sh"))
            cwd = resolve_cwd(cwd_arg, repo_root)
            if detach:
                result = spawn_detached(state_dir, cmd_argv, cwd, env)
                emit(json.dumps(result, ensure_ascii=False))
                rc = 0
            else:
                result = run_command(cmd_argv, cwd, env, timeout=timeout)
                emit(json.dumps(result, ensure_ascii=False))
                rc = int(bool(result.get("exit_code")))
        elif cmd == "read-file":
            if not (2 <= len(argv) <= 4):
                raise ValueError("usage: read-file <path> [start_line] [end_line]")
            target = resolve_user_path(argv[1], repo_root, state_dir)
            if not target.is_file():
                raise FileNotFoundError(f"file not found: {argv[1]}")
            emit(json.dumps(read_lines_bounded(target, argv[2:]), ensure_ascii=False))
            rc = 0
        elif cmd == "write-file":
            if len(argv) != 3:
                raise ValueError("usage: write-file <path> <content>")
            target = resolve_user_path(argv[1], repo_root, state_dir)
            emit(json.dumps(write_user_file(target, argv[2]), ensure_ascii=False))
            rc = 0
        else:
            emit(json.dumps({"error": f"command not allowed: {cmd}", "allowed": list(ALLOWED_COMMANDS)}))
            rc = 2
    except (ValueError, OSError, TimeoutError, subprocess.TimeoutExpired) as exc:
        emit(json.dumps({"error": str(exc)}, ensure_ascii=False))
        rc = 1

    append_audit_log(state_dir, argv, rc)
    return rc


def make_http_handler(env: dict[str, str]):
    state_dir = Path(env.get("REMOTE_AGENT_STATE_DIR", str(Path.home() / ".local/state/remote-agent-dispatch")))
    secret = ensure_hmac_secret(state_dir)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args) -> None:
            sys.stderr.write(f"[remote-agent-dispatch] {self.address_string()} - {fmt % args}\n")

        def _send(self, status: int, body: bytes, content_type: str = "application/json; charset=utf-8") -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:
            if self.path == "/healthz":
                self._send(200, b'{"ok":true}\n')
            else:
                self._send(404, b'{"error":"not found"}\n')

        def do_POST(self) -> None:
            if self.path != "/dispatch":
                self._send(404, b'{"error":"not found"}\n')
                return

            auth = self.headers.get("Authorization", "")
            if not auth.startswith("Bearer ") or not verify_hmac_token(secret, auth[7:]):
                self._send(401, b'{"error":"unauthorized"}\n')
                return

            try:
                length = int(self.headers.get("Content-Length", "0"))
                if length <= 0 or length > 1024 * 1024:
                    raise ValueError("invalid content length")
                payload = json.loads(self.rfile.read(length).decode("utf-8"))
                argv = payload.get("argv")
                if not isinstance(argv, list) or not all(isinstance(x, str) for x in argv):
                    raise ValueError("argv must be a list of strings")
            except Exception as exc:
                self._send(400, json.dumps({"error": str(exc)}).encode("utf-8"))
                return

            buf = io.StringIO()
            rc = dispatch(argv, env, buf)
            out_bytes = buf.getvalue().encode("utf-8")
            status = 200 if rc == 0 else (400 if rc == 2 else 422)
            self._send(status, out_bytes)

    return Handler


def run_server(listen: str, env: dict[str, str], poll_seconds: float = 5) -> int:
    state_dir = Path(env.get("REMOTE_AGENT_STATE_DIR", str(Path.home() / ".local/state/remote-agent-dispatch")))
    if close_expired_session(state_dir):
        sys.stderr.write("[remote-agent-dispatch] no valid token: not listening (run remote-agent-token)\n")
        return 0
    host, port_str = listen.rsplit(":", 1)
    server = ThreadingHTTPServer((host, int(port_str)), make_http_handler(env))
    sys.stderr.write(f"[remote-agent-dispatch] listening on http://{host}:{port_str}\n")

    def stop_when_expired() -> None:
        while not close_expired_session(state_dir):
            time.sleep(poll_seconds)
        sys.stderr.write("[remote-agent-dispatch] the last token expired: closing\n")
        server.shutdown()

    Thread(target=stop_when_expired, daemon=True).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


def main() -> int:
    env = dict(os.environ)
    orig = env.get("SSH_ORIGINAL_COMMAND")
    if orig is not None:
        try:
            argv = shlex.split(orig)
        except ValueError as exc:
            print(json.dumps({"error": f"invalid command syntax: {exc}"}))
            return 2
        return dispatch(argv, env)

    if len(sys.argv) >= 2 and sys.argv[1] == "--serve":
        parser = argparse.ArgumentParser(prog="remote-agent-dispatch --serve")
        parser.add_argument("--listen", default=env.get("REMOTE_AGENT_LISTEN", DEFAULT_LISTEN))
        ns = parser.parse_args(sys.argv[2:])
        return run_server(ns.listen, env)

    if len(sys.argv) >= 2 and sys.argv[1] == "--mint-token":
        parser = argparse.ArgumentParser(prog="remote-agent-token")
        parser.add_argument("--ttl", type=int, default=3600, help="Token TTL in seconds (60..86400, default: 3600)")
        parser.add_argument("--raw", action="store_true", help="Print only the raw token")
        ns = parser.parse_args(sys.argv[2:])
        state_dir = Path(env.get("REMOTE_AGENT_STATE_DIR", str(Path.home() / ".local/state/remote-agent-dispatch")))
        token, exp = open_session(state_dir, ns.ttl)
        if ns.raw:
            print(token)
        else:
            url = detect_funnel_url(env.get("REMOTE_AGENT_TAILSCALE_BIN", "tailscale"))
            exp_iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(exp))
            print(f"expires_at: {exp_iso}")
            print(f"REMOTE_AGENT_URL={url}")
            print(f"REMOTE_AGENT_TOKEN={token}")
        return 0

    return dispatch(sys.argv[1:], env)


if __name__ == "__main__":
    raise SystemExit(main())
