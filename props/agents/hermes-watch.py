#!/usr/bin/env python3
"""Look for new problems on this host and tell the user's phone about each one once.

Runs as root from a timer. The facts are queued before anything else happens, so a failed
investigation or delivery never loses them: whatever is left in the outbox goes out on the next run.
The investigation is a separate sandboxed unit; its output is untrusted text from the web.
"""
from __future__ import annotations

import json
import os
import pwd
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

STATE = Path(os.environ["WATCH_STATE"])
USER = os.environ["WATCH_USER"]
INVESTIGATE_UNIT = os.environ["WATCH_INVESTIGATE_UNIT"]
HEALTH_URL = os.environ["WATCH_HEALTH_URL"]
HEALTH_WAIT_S = float(os.environ.get("WATCH_HEALTH_WAIT_S", "60"))
BACKUP_DIR = Path(os.environ["WATCH_BACKUP_DIR"])
BACKUP_MAX_AGE_H = 36
DISK_MAX_PERCENT = 90
REPORT_MAX_CHARS = 2000

SEEN = STATE / "seen.json"
OUTBOX = STATE / "outbox"
FACTS = STATE / "facts"
REPORT = STATE / "report"


def failed_units(scope: str, *args: str) -> dict[str, str]:
    command = ["systemctl", *args, "list-units", "--failed", "--output=json"]
    result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    if result.returncode != 0:
        return {f"{scope}-manager": f"{scope}の systemd に問い合わせられません"}
    return {
        f"{scope}:{unit['unit']}": f"{scope}のユニット {unit['unit']}（{unit['description']}）が失敗しています"
        for unit in json.loads(result.stdout)
    }


def disk() -> dict[str, str]:
    usage = shutil.disk_usage("/")
    percent = 100 * usage.used // (usage.used + usage.free)
    return {"disk": f"ルートディスクの使用率が {percent}% です"} if percent >= DISK_MAX_PERCENT else {}


def backup() -> dict[str, str]:
    newest = max((p.stat().st_mtime for p in BACKUP_DIR.glob("*.zip")), default=None)
    if newest is None:
        return {"backup": "Hermes のバックアップがありません"}
    hours = int((time.time() - newest) // 3600)
    return {"backup": f"Hermes のバックアップが {hours} 時間取られていません"} if hours >= BACKUP_MAX_AGE_H else {}


def health() -> dict[str, str]:
    # Restarting for an update takes a while, so one refused connection is not a problem yet.
    deadline = time.monotonic() + HEALTH_WAIT_S
    while True:
        try:
            with urllib.request.urlopen(HEALTH_URL, timeout=10):
                return {}
        except urllib.error.HTTPError as e:
            if e.code < 500:
                return {}
        except OSError:
            pass
        if time.monotonic() >= deadline:
            return {"health": "Hermes の Webapp が応答しません"}
        time.sleep(5)


def investigate(facts: str) -> str:
    FACTS.write_text(facts)
    REPORT.unlink(missing_ok=True)
    subprocess.run(["systemctl", "start", INVESTIGATE_UNIT], check=False)
    try:
        return REPORT.read_text(errors="replace").strip()[:REPORT_MAX_CHARS]
    except FileNotFoundError:
        return ""


def deliver(message: str) -> bool:
    user = pwd.getpwnam(USER)
    env = {"HOME": user.pw_dir, "HERMES_HOME": f"{user.pw_dir}/.hermes", "PATH": os.environ["PATH"]}
    identity = {}
    if os.getuid() != user.pw_uid:
        identity = {"user": user.pw_uid, "group": user.pw_gid, "extra_groups": os.getgrouplist(USER, user.pw_gid)}
    command = ["hermes", "send", "--quiet", "--to", "push", "--file", "-"]
    result = subprocess.run(command, input=message, text=True, env=env, cwd=user.pw_dir, timeout=120, **identity)
    return result.returncode == 0


def main() -> int:
    OUTBOX.mkdir(parents=True, exist_ok=True)
    found = {
        **failed_units("システム"),
        **failed_units(USER, "--user", "--machine", f"{USER}@"),
        **disk(),
        **backup(),
        **health(),
    }
    seen = json.loads(SEEN.read_text()) if SEEN.exists() else []
    new = [text for key, text in found.items() if key not in seen]
    if new:
        facts = f"{os.uname().nodename} で問題が発生しています。\n" + "".join(f"- {text}\n" for text in new)
        queued = OUTBOX / f"{time.time_ns()}.txt"
        queued.write_text(facts)
        SEEN.write_text(json.dumps(list(found)))
        if report := investigate(facts):
            queued.write_text(f"{facts}\n自動調査（Web の情報・未確認）:\n{report}\n")
    else:
        SEEN.write_text(json.dumps(list(found)))

    for message in sorted(OUTBOX.iterdir()):
        if not deliver(message.read_text()):
            print(f"not delivered yet, kept for the next run: {message.name}", file=sys.stderr)
            return 1
        message.unlink()
    return 0


if __name__ == "__main__":
    sys.exit(main())
