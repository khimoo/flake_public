#!/usr/bin/env python3
"""Restricted SSH ForceCommand dispatcher for invoking t3 (pstack) and hermes safely.

Reads SSH_ORIGINAL_COMMAND (or CLI args when invoked directly for local testing),
validates the subcommand and repository boundary, and runs heavy agent jobs asynchronously.
"""
import json
import os
import re
import shlex
import subprocess
import sys
import time
import urllib.request
import uuid
from pathlib import Path


JOB_ID_RE = re.compile(r"^[A-Za-z0-9_-]{4,64}$")
THREAD_ID_RE = re.compile(r"^[A-Za-z0-9_-]{4,128}$")
REPO_NAME_RE = re.compile(r"^[A-Za-z0-9._-]+$")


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


def dispatch(argv: list[str], env: dict[str, str]) -> int:
    if not argv:
        print(json.dumps({"error": "missing command", "allowed": ["status", "t3-run", "hermes-run", "job-status", "job-log", "t3-show"]}))
        return 2

    repo_root = Path(env.get("REMOTE_AGENT_REPO_ROOT", str(Path.home() / "sagyo")))
    state_dir = Path(env.get("REMOTE_AGENT_STATE_DIR", str(Path.home() / ".local/state/remote-agent-dispatch")))
    t3_runner = env.get("REMOTE_AGENT_T3_RUNNER", "")
    t3_bin = env.get("REMOTE_AGENT_T3_BIN", "t3")
    hermes_bin = env.get("REMOTE_AGENT_HERMES_BIN", "hermes")

    cmd = argv[0]
    try:
        if cmd == "status":
            print(
                json.dumps(
                    {
                        "ok": True,
                        "repo_root": str(repo_root),
                        "repos": list_repos(repo_root),
                        "t3_server_up": t3_server_healthy(),
                        "t3_runner_exists": bool(t3_runner and os.path.isfile(t3_runner)),
                    },
                    ensure_ascii=False,
                )
            )
            return 0

        if cmd == "t3-run":
            if len(argv) < 3:
                raise ValueError("usage: t3-run <repo> <prompt>")
            repo = resolve_repo(repo_root, argv[1])
            prompt = " ".join(argv[2:])
            if not t3_runner or not os.path.isfile(t3_runner):
                raise FileNotFoundError(f"t3-pstack-run.sh not found: {t3_runner}")
            meta = spawn_async_job(state_dir, "t3", repo, ["bash", t3_runner, str(repo), prompt])
            print(json.dumps(meta, ensure_ascii=False))
            return 0

        if cmd == "hermes-run":
            if len(argv) < 3:
                raise ValueError("usage: hermes-run <repo> <prompt>")
            repo = resolve_repo(repo_root, argv[1])
            prompt = " ".join(argv[2:])
            meta = spawn_async_job(state_dir, "hermes", repo, [hermes_bin, "chat", "-q", prompt])
            print(json.dumps(meta, ensure_ascii=False))
            return 0

        if cmd == "job-status":
            if len(argv) != 2:
                raise ValueError("usage: job-status <job_id>")
            print(json.dumps(read_job_status(state_dir, argv[1]), ensure_ascii=False))
            return 0

        if cmd == "job-log":
            if len(argv) != 2:
                raise ValueError("usage: job-log <job_id>")
            print(read_job_log(state_dir, argv[1]), end="")
            return 0

        if cmd == "t3-show":
            if len(argv) != 2:
                raise ValueError("usage: t3-show <thread_id>")
            tid = validate_thread_id(argv[1])
            proc = subprocess.run([t3_bin, "thread", "show", tid], check=False)
            return proc.returncode

        print(json.dumps({"error": f"command not allowed: {cmd}"}))
        return 2
    except (ValueError, FileNotFoundError) as exc:
        print(json.dumps({"error": str(exc)}, ensure_ascii=False))
        return 1


def main() -> int:
    orig = os.environ.get("SSH_ORIGINAL_COMMAND")
    if orig is not None:
        try:
            argv = shlex.split(orig)
        except ValueError as exc:
            print(json.dumps({"error": f"invalid command syntax: {exc}"}))
            return 2
    else:
        argv = sys.argv[1:]
    return dispatch(argv, dict(os.environ))


if __name__ == "__main__":
    raise SystemExit(main())
