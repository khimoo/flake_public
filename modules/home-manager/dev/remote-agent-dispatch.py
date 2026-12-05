#!/usr/bin/env python3
"""Restricted dispatcher for invoking t3 (pstack) and hermes safely over HTTPS (Tailscale Funnel) or CLI.

Modes:
  --serve [--listen 127.0.0.1:8785]  Run local HTTP server accepting POST /dispatch with 1-hour HMAC Bearer token.
  --mint-token [--ttl 3600] [--raw]  Mint a 1-hour HMAC-SHA256 Bearer token and print Funnel URL + env vars.
  <subcommand> [args...]             Direct CLI invocation (also supports SSH_ORIGINAL_COMMAND).
"""
import argparse
import hashlib
import hmac
import io
import json
import os
import re
import secrets
import selectors
import shlex
import signal
import stat
import subprocess
import sys
import time
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
from contextlib import ExitStack
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock


JOB_ID_RE = re.compile(r"^[A-Za-z0-9_-]{4,64}$")
THREAD_ID_RE = re.compile(r"^[A-Za-z0-9_-]{4,128}$")
REPO_NAME_RE = re.compile(r"^[A-Za-z0-9._-]+$")
DEFAULT_LISTEN = "127.0.0.1:8785"
QUOTA_WINDOWS = ("5h", "weekly")
CLAUDE_CACHE_MAX_AGE = 30 * 60
CODEX_QUOTA_TIMEOUT = 3
AGY_QUOTA_TIMEOUT = 8


def json_object(value) -> dict:
    return value if isinstance(value, dict) else {}


def quota_number(value, maximum):
    return value if type(value) in (int, float) and 0 <= value <= maximum else None


def quota_datetime(value) -> datetime | None:
    try:
        if type(value) is int:
            return datetime.fromtimestamp(value, UTC) if value > 0 else None
        if isinstance(value, str) and "T" in value:
            dt = datetime.fromisoformat(value)
            if dt.utcoffset() is not None and dt.timestamp() > 0:
                return dt.astimezone(UTC)
    except (ValueError, OverflowError, OSError):
        pass
    return None


def quota_window(used_pct=None, reset=None) -> dict:
    dt = quota_datetime(reset)
    return {"used_pct": quota_number(used_pct, 100), "reset_at": dt.isoformat() if dt else None}


def quota_result(source: str, windows=None, note=None) -> dict:
    windows = windows or {}
    result = {key: windows.get(key, quota_window()) for key in QUOTA_WINDOWS}
    if note is None and any(None in window.values() for window in result.values()):
        note = "some quota fields are unavailable"
    return {**result, "source": source, "note": note}


def parse_claude_quota(config: dict, now: float) -> tuple[dict, str | None]:
    cache = json_object(config.get("cachedUsageUtilization"))
    account = json_object(config.get("oauthAccount")).get("accountUuid")
    if not isinstance(account, str) or not account or cache.get("accountUuid") != account:
        return {}, "no usage cache for the current Claude account; open /usage in Claude Code"
    fetched = quota_number(cache.get("fetchedAtMs"), now * 1000)
    if fetched is None or now - fetched / 1000 > CLAUDE_CACHE_MAX_AGE:
        return {}, "Claude usage cache is stale or undated; open /usage in Claude Code"

    usage = json_object(cache.get("utilization"))
    windows = {}
    expired = False
    for key, field in zip(QUOTA_WINDOWS, ("five_hour", "seven_day")):
        window = json_object(usage.get(field))
        reset = quota_datetime(window.get("resets_at"))
        if reset is not None and reset.timestamp() <= now:
            expired = True
        else:
            windows[key] = quota_window(window.get("utilization"), window.get("resets_at"))
    return windows, "a cached Claude quota window has expired; open /usage in Claude Code" if expired else None


def read_claude_quota(env: dict[str, str]) -> tuple[dict, str | None]:
    config_dir = env.get("CLAUDE_CONFIG_DIR")
    path = (Path(config_dir) / ".claude.json") if config_dir else (Path.home() / ".claude.json")
    # 認証ファイルは開かず、CLI が書いた使用量キャッシュだけを採用する。
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NONBLOCK), "rb") as fh:
        if not stat.S_ISREG(os.fstat(fh.fileno()).st_mode):
            return {}, "Claude usage cache is not a regular file"
        max_size = 4 * 1024 * 1024
        data = fh.read(max_size + 1)
    if len(data) > max_size:
        return {}, "Claude config exceeds the quota read size limit"
    return parse_claude_quota(json_object(json.loads(data)), time.time())


def parse_codex_quota(result: dict) -> dict:
    bucket = json_object(json_object(result.get("rateLimitsByLimitId")).get("codex"))
    if not bucket:
        legacy = json_object(result.get("rateLimits"))
        if legacy.get("limitId") == "codex":
            bucket = legacy
    windows = {}
    for field in ("primary", "secondary"):
        window = json_object(bucket.get(field))
        minutes = window.get("windowDurationMins")
        if type(minutes) is int and minutes in (300, 10080):
            key = "5h" if minutes == 300 else "weekly"
            reset = window.get("resetsAt")
            windows[key] = quota_window(window.get("usedPercent"), reset if type(reset) is int else None)
    return windows


def read_codex_quota(env: dict[str, str]) -> tuple[dict, str | None]:
    deadline = time.monotonic() + CODEX_QUOTA_TIMEOUT
    with subprocess.Popen(
        ["codex", "app-server", "--listen", "stdio://"], cwd="/", env=env,
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0,
    ) as proc, selectors.DefaultSelector() as selector:
        selector.register(proc.stdout, selectors.EVENT_READ)
        pending = b""
        size = 0

        def send(message):
            proc.stdin.write(json.dumps(message).encode() + b"\n")

        def receive(request_id):
            nonlocal pending, size
            while (remaining := deadline - time.monotonic()) > 0 and selector.select(remaining):
                chunk = os.read(proc.stdout.fileno(), 8192)
                if not chunk:
                    break
                size += len(chunk)
                if size > 256 * 1024:
                    raise ValueError("Codex response too large")
                pending += chunk
                while b"\n" in pending:
                    line, pending = pending.split(b"\n", 1)
                    message = json_object(json.loads(line))
                    if message.get("id") == request_id:
                        return message.get("result")
            if time.monotonic() >= deadline:
                raise TimeoutError
            return None

        try:
            send({"id": 0, "method": "initialize", "params": {
                "clientInfo": {"name": "remote-agent-dispatch", "version": "1"},
            }})
            if not isinstance(receive(0), dict):
                return {}, "Codex app-server initialization failed"
            send({"method": "initialized"})
            send({"id": 1, "method": "account/rateLimits/read"})
            result = receive(1)
            if not isinstance(result, dict):
                return {}, "Codex rate-limit request failed"
            return parse_codex_quota(result), None
        finally:
            # stdin を閉じても終了しない版で、タイムアウト後に wait が詰まらないようにする。
            proc.kill()


def parse_agy_quota(result: dict) -> tuple[dict, str | None]:
    command = json_object(result.get("command"))
    if result.get("status") != "SUCCESS" or command.get("name") != "usage" or result.get("num_turns") != 0:
        return {}, "Antigravity did not return a built-in usage report"
    groups = json_object(command.get("data")).get("groups")
    windows = {}
    for group in groups if isinstance(groups, list) else []:
        buckets = json_object(group).get("buckets")
        for raw in buckets if isinstance(buckets, list) else []:
            bucket = json_object(raw)
            key = bucket.get("window")
            if key not in QUOTA_WINDOWS or bucket.get("id") != f"gemini-{key}":
                continue
            remaining = quota_number(bucket.get("remaining_fraction"), 1)
            used = round((1 - remaining) * 100, 4) if remaining is not None else None
            windows[key] = quota_window(used, bucket.get("reset_time"))
    return windows, None


def read_agy_quota(env: dict[str, str]) -> tuple[dict, str | None]:
    proc = subprocess.run(
        ["agy", "--log-file", os.devnull, "-p", "/usage", "--output-format", "json"],
        cwd="/", env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL, timeout=AGY_QUOTA_TIMEOUT, check=True,
    )
    return parse_agy_quota(json_object(json.loads(proc.stdout)))


def collect_quotas(env: dict[str, str]) -> dict:
    def collect(source, reader):
        # 例外本文・CLI の生データは認証情報を含み得るため返さない。
        try:
            windows, note = reader(env)
            return quota_result(source, windows, note)
        except (TimeoutError, subprocess.TimeoutExpired):
            note = "quota check timed out"
        except FileNotFoundError:
            note = "quota source is missing"
        except Exception:
            note = "quota check failed"
        return quota_result(source, note=note)

    providers = {
        "claude": ("claude:cachedUsageUtilization", read_claude_quota),
        "codex": ("codex:account/rateLimits/read", read_codex_quota),
        "agy": ("agy:/usage:gemini", read_agy_quota),
    }
    with ThreadPoolExecutor(max_workers=len(providers)) as pool:
        pending = {key: pool.submit(collect, *provider) for key, provider in providers.items()}
        return {key: future.result() for key, future in pending.items()}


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


def resolve_repo(repo_root: Path, repo_name: str) -> Path:
    if not REPO_NAME_RE.match(repo_name) or repo_name in (".", ".."):
        raise ValueError(f"invalid repository name: {repo_name!r}")
    root_resolved = repo_root.resolve()
    candidate = (root_resolved / repo_name).resolve()
    try:
        candidate.relative_to(root_resolved)
    except ValueError as exc:
        raise ValueError(f"repository escapes root: {repo_name!r}") from exc
    if not (candidate / ".git").exists():
        raise ValueError(f"not a git repository under {root_resolved}: {repo_name!r}")
    return candidate


REPO_COMMANDS = ("read-file", "git-info", "apply-patch", "run-cmd")
REPO_OUTPUT_LIMIT = 256 * 1024
PATCH_LOCK = Lock()
GIT_INFO_ARGS = {
    "status": ["status", "--short", "--branch"],
    "diff": ["diff", "--no-ext-diff", "--no-textconv", "HEAD", "--"],
    "log": ["log", "-10", "--oneline"],
}


def read_repo_file(repo: Path, path: str, bounds: list[str]) -> dict:
    parts = path.split("/")
    if any(part.lower() in ("", ".", "..", ".git") for part in parts):
        raise ValueError("invalid repository-relative path")
    start = int(bounds[0]) if bounds else 1
    end = int(bounds[1]) if len(bounds) == 2 else None
    if start < 1 or (end is not None and end < start):
        raise ValueError("invalid line range")

    with ExitStack() as stack:
        directory = os.open(repo, os.O_DIRECTORY | os.O_NOFOLLOW)
        stack.callback(os.close, directory)
        for part in parts[:-1]:
            directory = os.open(part, os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
            stack.callback(os.close, directory)
        fd = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
        with os.fdopen(fd, "rb") as file:
            info = os.fstat(file.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise ValueError("expected a regular file with one link")
            data = file.read(REPO_OUTPUT_LIMIT + 1)
    if len(data) > REPO_OUTPUT_LIMIT:
        raise ValueError("file exceeds 256 KiB")
    lines = data.decode("utf-8").splitlines(keepends=True)
    return {"start_line": start, "end_line": min(len(lines), end or len(lines)),
            "content": "".join(lines[start - 1:end])}


def repo_process(argv: list[str], repo: Path, env: dict, data: bytes | None = None) -> dict:
    deadline = time.monotonic() + 120
    with subprocess.Popen(
        argv, cwd=repo, env=env, stdin=subprocess.PIPE if data is not None else subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
    ) as proc, selectors.DefaultSelector() as selector:
        selector.register(proc.stdout, selectors.EVENT_READ)
        pending = memoryview(data or b"")
        if data:
            selector.register(proc.stdin, selectors.EVENT_WRITE)
        elif proc.stdin:
            proc.stdin.close()
        output = bytearray()
        try:
            while selector.get_map():
                ready = selector.select(max(0, deadline - time.monotonic()))
                if not ready:
                    raise TimeoutError("repository command timed out")
                for key, _ in ready:
                    if key.fileobj is proc.stdin:
                        try:
                            pending = pending[os.write(key.fd, pending[:4096]):]
                        except BrokenPipeError:
                            pending = pending[len(pending):]
                        if not pending:
                            selector.unregister(key.fileobj)
                            proc.stdin.close()
                    else:
                        chunk = os.read(key.fd, 8192)
                        if not chunk:
                            selector.unregister(key.fileobj)
                        output.extend(chunk)
                        if len(output) > REPO_OUTPUT_LIMIT:
                            raise ValueError("command output exceeds 256 KiB")
            code = proc.wait(timeout=max(0, deadline - time.monotonic()))
        finally:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
    return {"exit_code": code, "output": output.decode("utf-8", errors="replace")}


def sandbox_command(repo: Path, args: list[str], env: dict, git_info: bool) -> list[str]:
    if not git_info:
        if args[0] == "bash":
            allowed = args == ["bash", "scripts/check.sh"]
        elif args[0] == "nix":
            allowed = args[1:2] in (["build"], ["eval"]) or args[1:3] == ["flake", "check"]
        else:
            allowed = args[0] in ("python3", "ctest", "cmake", "rg", "fd", "ls")
        if not allowed:
            raise ValueError("repository command not allowed")

    entries = (os.path.realpath(entry) for entry in env["PATH"].split(":") if entry.startswith("/"))
    path = ":".join(dict.fromkeys(entry for entry in entries if entry.startswith("/nix/store/")))
    sandbox = [
        "bwrap", "--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent",
        "--ro-bind", "/nix/store", "/nix/store", "--dev", "/dev", "--proc", "/proc",
        "--tmpfs", "/tmp", "--dir", "/tmp/home", "--setenv", "HOME", "/tmp/home",
        "--setenv", "PATH", path, "--setenv", "NIX_REMOTE", "local",
        "--setenv", "NIX_CONFIG", "experimental-features = nix-command flakes\nsandbox = false",
        "--overlay-src", str(repo), "--tmp-overlay", "/workspace", "--chdir", "/workspace",
    ]
    if args[0] in ("nix", "bash"):
        sandbox.extend(("--overlay-src", "/nix/store", "--tmp-overlay", "/nix/store"))
    if args[0] == "bash":
        sandbox.extend(("--ro-bind", "/dev/null", "/workspace/.git/config"))
    elif not git_info:
        sandbox.extend(("--perms", "0555", "--tmpfs", "/workspace/.git"))
    return [*sandbox, "--", *args]


def dispatch_repo_command(cmd: str, repo: Path, args: list[str], env: dict) -> dict:
    if not (repo / ".git").is_dir() or (repo / ".git").is_symlink():
        raise ValueError("expected a checkout with a local .git directory")
    if cmd == "read-file" and 1 <= len(args) <= 3:
        return read_repo_file(repo, args[0], args[1:])

    process_env = {
        "PATH": env.get("PATH", os.defpath),
        "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_OPTIONAL_LOCKS": "0", "LC_ALL": "C",
    }
    if cmd == "apply-patch" and len(args) == 1:
        data = args[0].encode("utf-8")
        if len(data) > REPO_OUTPUT_LIMIT:
            raise ValueError("patch exceeds 256 KiB")
        process_env["GIT_DIR"] = os.devnull
        with PATCH_LOCK:
            check = repo_process(["git", "apply", "--check", "-"], repo, process_env, data)
            if check["exit_code"]:
                return check
            return repo_process(["git", "apply", "-"], repo, process_env, data)

    if cmd in ("git-info", "run-cmd"):
        git_args = args[1:] if args[:1] == ["git"] and cmd == "run-cmd" else args
        git_info = cmd == "git-info" or args[:1] == ["git"]
        if git_info:
            if len(git_args) != 1 or git_args[0] not in GIT_INFO_ARGS:
                raise ValueError("expected git status, diff or log")
            args = ["git", "--no-pager", "-c", "core.fsmonitor=false", *GIT_INFO_ARGS[git_args[0]]]
        if args:
            return repo_process(sandbox_command(repo, args, process_env, git_info), repo, process_env)
    raise ValueError(f"invalid arguments for {cmd}")


def parse_t3_run(args: list[str]) -> tuple[list[str], str, str]:
    if any("\0" in arg for arg in args):
        raise ValueError("t3-run arguments cannot contain NUL")

    options = []
    preset = None
    index = 0
    while index < len(args) and args[index].startswith("-"):
        flag = args[index]
        index += 1
        if flag == "--":
            break
        if flag not in ("--provider", "--model", "--preset"):
            raise ValueError(f"unknown t3-run option: {flag!r}")
        if index == len(args) or not args[index] or args[index].startswith("-"):
            raise ValueError(f"{flag} requires a value")
        value = args[index]
        index += 1
        if flag == "--preset":
            if value != "sol":
                raise ValueError(f"unknown t3-run preset: {value!r}")
            preset = value
        else:
            options.extend((flag, value))

    if len(args) - index < 2:
        raise ValueError("usage: t3-run [--provider NAME] [--model SLUG] [--preset sol] [--] <repo> <prompt>")
    if preset:
        if options:
            raise ValueError("--preset cannot be combined with --provider or --model")
        # 4996275 の runner が受け取る --provider / --model に展開する。
        options = ["--provider", "codex", "--model", "gpt-6.2-sol"]
    return options, args[index], " ".join(args[index + 1:])


def validate_job_id(job_id: str) -> str:
    if not JOB_ID_RE.match(job_id):
        raise ValueError(f"invalid job_id: {job_id!r}")
    return job_id


def validate_thread_id(thread_id: str) -> str:
    if not THREAD_ID_RE.match(thread_id):
        raise ValueError(f"invalid thread_id: {thread_id!r}")
    return thread_id


def pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def t3_server_healthy(port: int = 3773) -> bool:
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=2) as resp:
            return resp.status < 500
    except Exception:
        return False


def list_repos(repo_root: Path) -> list[str]:
    if not repo_root.is_dir():
        return []
    return sorted(p.name for p in repo_root.iterdir() if p.is_dir() and (p / ".git").exists())


def spawn_async_job(state_dir: Path, kind: str, repo: Path, cmd: list[str]) -> dict:
    job_id = f"{time.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:8]}"
    job_dir = state_dir / "jobs" / job_id
    job_dir.mkdir(parents=True, exist_ok=True)

    meta_path = job_dir / "meta.json"
    log_path = job_dir / "output.log"
    exit_path = job_dir / "exit_code"
    runner_path = job_dir / "run.sh"

    quoted_cmd = " ".join(shlex.quote(c) for c in cmd)
    runner_script = (
        "#!/usr/bin/env bash\n"
        "set +e\n"
        f"cd {shlex.quote(str(repo))}\n"
        f"{quoted_cmd} > {shlex.quote(str(log_path))} 2>&1\n"
        "rc=$?\n"
        f"printf '%s\\n' \"$rc\" > {shlex.quote(str(exit_path))}\n"
        "exit 0\n"
    )
    runner_path.write_text(runner_script, encoding="utf-8")
    os.chmod(runner_path, 0o700)

    proc = subprocess.Popen(
        ["bash", str(runner_path)],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    meta = {
        "job_id": job_id,
        "kind": kind,
        "repo": repo.name,
        "pid": proc.pid,
        "started_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    return meta


def read_job_status(state_dir: Path, job_id: str) -> dict:
    validate_job_id(job_id)
    job_dir = state_dir / "jobs" / job_id
    meta_path = job_dir / "meta.json"
    if not meta_path.is_file():
        raise FileNotFoundError(f"job not found: {job_id}")
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    exit_path = job_dir / "exit_code"
    if exit_path.is_file():
        rc = int(exit_path.read_text(encoding="utf-8").strip())
        if rc == 0:
            state = "completed"
        elif rc == 2 and meta.get("kind") == "t3":
            state = "waiting_for_gui_answer"
        else:
            state = "failed"
        meta["status"] = state
        meta["exit_code"] = rc
    else:
        meta["status"] = "running" if pid_alive(int(meta["pid"])) else "stopped_without_exit"
        meta["exit_code"] = None
    return meta


def read_job_log(state_dir: Path, job_id: str, tail_bytes: int = 16384) -> str:
    validate_job_id(job_id)
    log_path = state_dir / "jobs" / job_id / "output.log"
    if not log_path.is_file():
        raise FileNotFoundError(f"job log not found: {job_id}")
    data = log_path.read_bytes()
    if len(data) > tail_bytes:
        data = data[-tail_bytes:]
    return data.decode("utf-8", errors="replace")


def dispatch(argv: list[str], env: dict[str, str], out=None) -> int:
    out = sys.stdout if out is None else out
    emit = partial(print, file=out)
    if not argv:
        emit(json.dumps({"error": "missing command", "allowed": ["status", "quota", "t3-run", "hermes-run", "job-status", "job-log", "t3-show", *REPO_COMMANDS]}))
        return 2

    repo_root = Path(env.get("REMOTE_AGENT_REPO_ROOT", str(Path.home() / "sagyo")))
    state_dir = Path(env.get("REMOTE_AGENT_STATE_DIR", str(Path.home() / ".local/state/remote-agent-dispatch")))
    t3_runner = env.get("REMOTE_AGENT_T3_RUNNER", "")
    t3_bin = env.get("REMOTE_AGENT_T3_BIN", "t3")
    hermes_bin = env.get("REMOTE_AGENT_HERMES_BIN", "hermes")

    cmd = argv[0]
    try:
        if cmd in REPO_COMMANDS:
            if len(argv) < 3 or any("\0" in arg for arg in argv):
                raise ValueError(f"invalid arguments for {cmd}")
            repo = resolve_repo(repo_root, argv[1])
            if (repo_root / argv[1]).is_symlink():
                raise ValueError("repository symlinks are not supported")
            result = dispatch_repo_command(cmd, repo, argv[2:], env)
            emit(json.dumps(result, ensure_ascii=False))
            return int(bool(result.get("exit_code")))
        if cmd == "quota":
            if len(argv) != 1:
                raise ValueError("usage: quota")
            emit(json.dumps({"ok": True, "quotas": collect_quotas(env)}))
            return 0
        if cmd == "status":
            emit(
                json.dumps(
                    {
                        "ok": True,
                        "repo_root": str(repo_root),
                        "repos": list_repos(repo_root),
                        "t3_server_up": t3_server_healthy(),
                        "t3_runner_exists": bool(t3_runner and os.path.isfile(t3_runner)),
                        "quotas": collect_quotas(env),
                    },
                    ensure_ascii=False,
                )
            )
            return 0

        if cmd == "t3-run":
            options, repo_name, prompt = parse_t3_run(argv[1:])
            repo = resolve_repo(repo_root, repo_name)
            if not t3_runner or not os.path.isfile(t3_runner):
                raise FileNotFoundError(f"t3-pstack-run.sh not found: {t3_runner}")
            meta = spawn_async_job(state_dir, "t3", repo, ["bash", t3_runner, *options, str(repo), prompt])
            emit(json.dumps(meta, ensure_ascii=False))
            return 0

        if cmd == "hermes-run":
            if len(argv) < 3:
                raise ValueError("usage: hermes-run <repo> <prompt>")
            repo = resolve_repo(repo_root, argv[1])
            prompt = " ".join(argv[2:])
            meta = spawn_async_job(state_dir, "hermes", repo, [hermes_bin, "chat", "-q", prompt])
            emit(json.dumps(meta, ensure_ascii=False))
            return 0

        if cmd == "job-status":
            if len(argv) != 2:
                raise ValueError("usage: job-status <job_id>")
            emit(json.dumps(read_job_status(state_dir, argv[1]), ensure_ascii=False))
            return 0

        if cmd == "job-log":
            if len(argv) != 2:
                raise ValueError("usage: job-log <job_id>")
            emit(read_job_log(state_dir, argv[1]), end="")
            return 0

        if cmd == "t3-show":
            if len(argv) != 2:
                raise ValueError("usage: t3-show <thread_id>")
            tid = validate_thread_id(argv[1])
            proc = subprocess.run([t3_bin, "thread", "show", tid], capture_output=True, text=True, check=False)
            out.write(proc.stdout)
            if proc.returncode != 0 and proc.stderr:
                out.write(proc.stderr)
            return proc.returncode

        emit(json.dumps({"error": f"command not allowed: {cmd}"}))
        return 2
    except (ValueError, OSError, subprocess.TimeoutExpired) as exc:
        emit(json.dumps({"error": str(exc)}, ensure_ascii=False))
        return 1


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
            # status の取得中に別のリクエストが来ても stdout を共有しない。
            rc = dispatch(argv, env, buf)
            out_bytes = buf.getvalue().encode("utf-8")
            ctype = "text/plain; charset=utf-8" if argv and argv[0] in ("job-log", "t3-show") else "application/json; charset=utf-8"
            status = 200 if rc == 0 else (400 if rc == 2 else 422)
            self._send(status, out_bytes, content_type=ctype)

    return Handler


def run_server(listen: str, env: dict[str, str]) -> int:
    host, port_str = listen.rsplit(":", 1)
    server = ThreadingHTTPServer((host, int(port_str)), make_http_handler(env))
    sys.stderr.write(f"[remote-agent-dispatch] listening on http://{host}:{port_str}\n")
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
        secret = ensure_hmac_secret(state_dir)
        token, exp = mint_hmac_token(secret, ttl_seconds=ns.ttl)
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
