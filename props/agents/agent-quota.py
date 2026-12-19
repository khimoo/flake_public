#!/usr/bin/env python3
"""Report 5-hour and weekly quota usage across Claude, Codex, and Antigravity (Gemini)."""
import json
import os
import selectors
import stat
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
from pathlib import Path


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
                "clientInfo": {"name": "agent-quota", "version": "1"},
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


def main() -> int:
    print(json.dumps({"ok": True, "quotas": collect_quotas(dict(os.environ))}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
