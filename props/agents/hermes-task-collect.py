#!/usr/bin/env python3
"""Collect task candidates from qml-media-pinboard and memex (read-only) and sync to Hermes."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

SUPPORTED_EXTS = {
    ".png", ".jpg", ".jpeg", ".webp", ".heic", ".heif", ".gif", ".bmp", ".tiff", ".tif",
    ".pdf", ".txt", ".md", ".csv",
}

QUESTIONS = {
    "is_task": {
        "type": "noul",
        "instructions": (
            "Does this item require an action, reply, payment, administrative procedure, "
            "or scheduling from the user (as opposed to purely reference material, a meme, or a passive note)?"
        ),
    },
    "urgency": {
        "type": "choice",
        "instructions": "How urgent is the required action?",
        "criteria": {
            "immediate": "Deadline within 3 days, payment due, legal or official notice, or urgent reply",
            "soon": "Deadline within 2 weeks or normal reply/scheduling needed",
            "later": "No near deadline or low-priority task",
            "unsure": "Unclear or ambiguous whether or when action is needed",
        },
    },
    "source_type": {
        "type": "choice",
        "instructions": "What kind of source is this item?",
        "criteria": {
            "paper_mail": "Photograph or scan of physical mail, bill, postcard, or paper document",
            "chat_screenshot": "Screenshot of a messaging app such as LINE, Slack, or Discord",
            "other": "Other image, document, or note",
        },
    },
}

TASK_RE = re.compile(r"^\s*-\s*\[([ /ws])\]\s+(.+)$")
DUE_RE = re.compile(r"📅\s*(\d{4}-\d{2}-\d{2})")
SCHED_RE = re.compile(r"⏳\s*(\d{4}-\d{2}-\d{2})")
START_RE = re.compile(r"🛫\s*(\d{4}-\d{2}-\d{2})")
MEMEX_SCAN_DIRS = ("LifeState/Action", "LifeState/Admin", "LifeLogs/Dailies", "LifeLogs/Reviews")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def classify_card(path: Path, gemini_decide: str) -> dict[str, Any]:
    cmd = [
        gemini_decide,
        "batch",
        "--file",
        str(path),
        "--questions",
        json.dumps(QUESTIONS, ensure_ascii=False),
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=90)
    if proc.returncode != 0:
        return {
            "is_task": "unsure",
            "is_task_score": None,
            "urgency": "unsure",
            "source_type": "other",
            "error": proc.stderr.strip()[:200],
        }
    data = json.loads(proc.stdout)
    answers = data.get("answers", {})
    score = float(answers.get("is_task", {}).get("noul", 0.5))
    if score >= 0.65:
        is_task = "yes"
    elif score >= 0.35:
        is_task = "unsure"
    else:
        is_task = "no"
    return {
        "is_task": is_task,
        "is_task_score": round(score, 4),
        "urgency": answers.get("urgency", {}).get("choice", "unsure"),
        "source_type": answers.get("source_type", {}).get("choice", "other"),
    }


def collect_pinboard(board_json: Path, state_dir: Path, gemini_decide: str) -> list[dict[str, Any]]:
    seen_path = state_dir / "seen.json"
    seen: dict[str, dict[str, Any]] = json.loads(seen_path.read_text(encoding="utf-8")) if seen_path.exists() else {}
    if not board_json.is_file():
        return []
    board = json.loads(board_json.read_text(encoding="utf-8"))
    cards = board.get("cards", [])
    if not isinstance(cards, list):
        return []

    now_iso = datetime.now(timezone.utc).isoformat()
    active_items: list[dict[str, Any]] = []
    dirty = False

    for card in cards:
        raw_path = card.get("path") if isinstance(card, dict) else None
        if not isinstance(raw_path, str):
            continue
        path = Path(raw_path)
        if not path.is_file() or path.suffix.lower() not in SUPPORTED_EXTS:
            continue
        digest = sha256_file(path)
        entry = seen.get(digest)
        if entry is None:
            result = classify_card(path, gemini_decide)
            entry = {
                "id": digest,
                "first_seen": now_iso,
                "name": path.name,
                **result,
            }
            seen[digest] = entry
            dirty = True
        if entry.get("is_task") != "no":
            active_items.append({
                "id": digest,
                "source": "pinboard",
                "is_task": entry.get("is_task", "unsure"),
                "urgency": entry.get("urgency", "unsure"),
                "source_type": entry.get("source_type", "other"),
                "title": path.name,
                "due": None,
                "ref": str(path),
                "first_seen": entry.get("first_seen", now_iso),
            })

    if dirty:
        state_dir.mkdir(parents=True, exist_ok=True)
        tmp = seen_path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(seen, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(seen_path)

    return active_items


def collect_memex(memex_dir: Path) -> list[dict[str, Any]]:
    if not memex_dir.is_dir():
        return []
    items: list[dict[str, Any]] = []
    for rel_dir in MEMEX_SCAN_DIRS:
        base = memex_dir / rel_dir
        if not base.is_dir():
            continue
        for md in sorted(base.rglob("*.md")):
            rel_path = md.relative_to(memex_dir).as_posix()
            try:
                lines = md.read_text(encoding="utf-8", errors="ignore").splitlines()
            except OSError:
                continue
            for idx, line in enumerate(lines, start=1):
                m = TASK_RE.match(line)
                if not m:
                    continue
                status_sym, body = m.group(1), m.group(2).strip()
                due_m = DUE_RE.search(body)
                sched_m = SCHED_RE.search(body)
                start_m = START_RE.search(body)
                items.append({
                    "id": f"{rel_path}:{idx}",
                    "source": "memex",
                    "bucket": rel_dir,
                    "status": status_sym,
                    "is_task": "yes",
                    "urgency": "immediate" if due_m else "later",
                    "title": body,
                    "due": due_m.group(1) if due_m else None,
                    "scheduled": sched_m.group(1) if sched_m else None,
                    "start": start_m.group(1) if start_m else None,
                    "has_life_tag": "#生活" in body,
                    "ref": rel_path,
                })
    return items


def push_remote(remote_host: str, remote_dir: str, payload_files: dict[str, str]) -> None:
    script = """\
import json, os, sys
d = os.path.expanduser(sys.argv[1])
os.makedirs(d, mode=0o700, exist_ok=True)
for name, content in json.load(sys.stdin).items():
    p = os.path.join(d, name)
    t = p + ".tmp"
    with open(t, "w", encoding="utf-8") as f:
        f.write(content)
    os.replace(t, p)
"""
    proc = subprocess.run(
        [
            "ssh",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            remote_host,
            # ssh は引数を空白で連結してリモートのシェルに渡すため、quote が要る。
            shlex.join(["python3", "-c", script, remote_dir]),
        ],
        input=json.dumps(payload_files, ensure_ascii=False),
        text=True,
        capture_output=True,
        timeout=60,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"remote sync failed ({remote_host}): {proc.stderr.strip()}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Collect pinboard and memex task candidates.")
    parser.add_argument("--no-sync", action="store_true", help="Write local JSON only without SSH sync.")
    args = parser.parse_args()

    state_dir = Path(os.environ.get("STATE_DIR", Path.home() / ".local/state/hermes-task-collector")).expanduser()
    board_json = Path(os.environ.get("BOARD_JSON", Path.home() / ".local/state/qml-media-pinboard/board.json")).expanduser()
    memex_dir = Path(os.environ.get("MEMEX_DIR", Path.home() / "sagyo/memex")).expanduser()
    gemini_decide = os.environ.get("GEMINI_DECIDE_BIN", "gemini-decide")
    remote_host = os.environ.get("REMOTE_HOST", "").strip()
    remote_dir = os.environ.get("REMOTE_STATE_DIR", "~/.local/state/hermes-task-triage").strip()

    state_dir.mkdir(parents=True, exist_ok=True)
    generated_at = datetime.now(timezone.utc).isoformat()

    pinboard_doc = {
        "generated_at": generated_at,
        "items": collect_pinboard(board_json, state_dir, gemini_decide),
    }
    memex_doc = {
        "generated_at": generated_at,
        "items": collect_memex(memex_dir),
    }

    pinboard_str = json.dumps(pinboard_doc, ensure_ascii=False, indent=2)
    memex_str = json.dumps(memex_doc, ensure_ascii=False, indent=2)
    (state_dir / "pinboard.json").write_text(pinboard_str, encoding="utf-8")
    (state_dir / "memex.json").write_text(memex_str, encoding="utf-8")

    if not args.no_sync and remote_host:
        push_remote(remote_host, remote_dir, {"pinboard.json": pinboard_str, "memex.json": memex_str})

    return 0


if __name__ == "__main__":
    sys.exit(main())