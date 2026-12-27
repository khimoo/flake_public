#!/usr/bin/env python3
"""Sync the task queue of the Hermes host with qml-media-pinboard and memex on this workstation.

First it applies the changes that hermes-task queued, and then it sends what the board and the notes hold.
"""
from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from collections import Counter
from collections.abc import Callable, Iterator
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

TASK_RE = re.compile(r"^(?P<bullet>\s*-\s*)\[(?P<symbol>.)\]\s+(?P<body>.*\S)")
CLOSED_DATE = re.compile(r"\s*[✅❌]\s*\d{4}-\d{2}-\d{2}\s*$")
DUE_RE = re.compile(r"📅\s*(\d{4}-\d{2}-\d{2})")
SCHED_RE = re.compile(r"⏳\s*(\d{4}-\d{2}-\d{2})")
START_RE = re.compile(r"🛫\s*(\d{4}-\d{2}-\d{2})")
MEMEX_NOTE_DIRS = ("LifeState/Action", "LifeState/Admin")
MEMEX_SCAN_DIRS = (*MEMEX_NOTE_DIRS, "LifeLogs/Dailies", "LifeLogs/Reviews")
OPEN_SYMBOLS = " /ws"
NOTE_MAX_CHARS = 32768


class Conflict(Exception):
    """The change no longer fits the files, so a person has to decide."""


class Postponed(Exception):
    """The change cannot be applied now, so it stays queued for the next run."""


def replace_file(path: Path, text: str) -> None:
    tmp = path.with_name(f".{path.name}.tmp")
    tmp.write_text(text, encoding="utf-8", newline="")
    if path.exists():
        shutil.copymode(path, tmp)
    tmp.replace(path)


def normalize(body: str) -> str:
    return " ".join(CLOSED_DATE.sub("", body).split())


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


def card_title(path: Path) -> str:
    if path.suffix.lower() in {".md", ".txt"}:
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if text := line.strip("#").strip():
                return text[:120]
    return path.name


def collect_pinboard(board_json: Path, state_dir: Path, gemini_decide: str) -> list[dict[str, Any]]:
    seen_path = state_dir / "seen.json"
    seen: dict[str, dict[str, Any]] = json.loads(seen_path.read_text(encoding="utf-8")) if seen_path.exists() else {}
    board = json.loads(board_json.read_text(encoding="utf-8"))

    items: dict[str, dict[str, Any]] = {}
    dirty = False

    for card in board["cards"]:
        path = Path(card["path"])
        if not path.is_file() or path.suffix.lower() not in SUPPORTED_EXTS:
            continue
        digest = sha256_file(path)
        entry = seen.get(digest)
        if entry is None:
            result = classify_card(path, gemini_decide)
            entry = {
                "id": digest,
                "first_seen": datetime.now(timezone.utc).isoformat(),
                "name": path.name,
                **result,
            }
            seen[digest] = entry
            dirty = True
        items[digest] = {
            "origin_key": f"pinboard:{digest}",
            "ref_path": str(path),
            "title": card_title(path),
            "is_task": entry["is_task"],
            "urgency": entry["urgency"],
            "source_type": entry["source_type"],
        }

    if dirty:
        replace_file(seen_path, json.dumps(seen, ensure_ascii=False, indent=2))

    return list(items.values())


def memex_files(memex_dir: Path, rel_dirs: tuple[str, ...]) -> Iterator[tuple[str, str, str]]:
    """Yield the scanned directory, the path below the vault and the text of every note.

    A note that is left out counts as finished on the Hermes host, so an unreadable one stops the run.
    """
    vault = memex_dir.resolve()
    for rel_dir in rel_dirs:
        for path in sorted((memex_dir / rel_dir).rglob("*.md")):
            if path.is_file() and path.resolve().is_relative_to(vault):
                yield rel_dir, path.relative_to(memex_dir).as_posix(), path.read_bytes().decode("utf-8", "ignore")


def collect_memex(memex_dir: Path) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    for bucket, rel_path, text in memex_files(memex_dir, MEMEX_SCAN_DIRS):
        seen: Counter[str] = Counter()
        for line in text.splitlines():
            m = TASK_RE.match(line)
            if not m or m["symbol"] not in OPEN_SYMBOLS:
                continue
            body = m["body"]
            # hermes-task computes the same keys for the tasks that it creates.
            key = f"memex:{rel_path}:{hashlib.sha256(normalize(body).encode()).hexdigest()}"
            seen[key] += 1
            due_m = DUE_RE.search(body)
            sched_m = SCHED_RE.search(body)
            start_m = START_RE.search(body)
            items.append({
                "origin_key": key if seen[key] == 1 else f"{key}#{seen[key]}",
                "ref_path": rel_path,
                "raw_line": body,
                "title": body,
                "bucket": bucket,
                "status": m["symbol"],
                "urgency": "soon" if due_m else "later",
                "due": due_m.group(1) if due_m else None,
                "scheduled": sched_m.group(1) if sched_m else None,
                "start_date": start_m.group(1) if start_m else None,
                "has_life_tag": "#生活" in body,
            })
    return items


def collect_notes(memex_dir: Path) -> list[dict[str, str]]:
    notes = []
    for _, rel_path, text in memex_files(memex_dir, MEMEX_NOTE_DIRS):
        content = text if len(text) <= NOTE_MAX_CHARS else text[:NOTE_MAX_CHARS].rpartition("\n")[0]
        notes.append({"rel_path": rel_path, "sha256": hashlib.sha256(text.encode()).hexdigest(), "content": content})
    return notes


def in_vault(memex_dir: Path, rel_path: str) -> Path:
    target = (memex_dir / rel_path).resolve()
    if not target.is_relative_to(memex_dir.resolve()):
        raise Conflict("path outside the vault")
    return target


def read_note(memex_dir: Path, rel_path: str) -> tuple[Path, str]:
    target = in_vault(memex_dir, rel_path)
    try:
        return target, target.read_bytes().decode("utf-8")
    except FileNotFoundError:
        raise Conflict("the note does not exist") from None
    except UnicodeDecodeError:
        raise Conflict("the note is not UTF-8") from None


TASKS_TAIL = re.compile(
    r"(?:\s+(?:#[^\s#]+|[📅📆🗓⏳⌛🛫➕✅❌]\ufe0f?\s*\d{4}-\d{2}-\d{2}"
    r"|🔁\ufe0f?\s*[a-zA-Z0-9, !]+|[🏁🆔]\ufe0f?\s*\S+|⛔\ufe0f?\s*[\w,-]+|[⏫🔼🔽⏬🔺]\ufe0f?))+$"
)


def with_reason(raw_line: str, reason: str) -> str:
    m = TASKS_TAIL.search(raw_line)
    head, tail = (raw_line[: m.start()], raw_line[m.start() :]) if m else (raw_line, "")
    suffix = f"({reason})"
    if head.endswith(suffix):
        return raw_line
    return f"{head} {suffix}{tail}" if head else f"{suffix}{tail}"


def set_status(memex_dir: Path, payload: dict[str, Any]) -> None:
    target, text = read_note(memex_dir, payload["rel_path"])
    symbol, raw_line = payload["new_status"], payload["raw_line"]
    new_body = raw_line
    if symbol == "x":
        new_body = f"{CLOSED_DATE.sub('', raw_line)} ✅ {payload['done_date']}"
    elif symbol == "w":
        new_body = with_reason(raw_line, payload["wait_reason"])

    lines = text.splitlines(keepends=True)
    tasks = [(index, m) for index, line in enumerate(lines) if (m := TASK_RE.match(line))]
    open_matches = [
        (index, m) for index, m in tasks
        if m["symbol"] in OPEN_SYMBOLS and normalize(m["body"]) == normalize(raw_line)
    ]
    if len(open_matches) == 1:
        index, m = open_matches[0]
        line_end = lines[index][len(lines[index].rstrip()):].lstrip(" \t")
        lines[index] = f"{m['bullet']}[{symbol}] {new_body}{line_end}"
        replace_file(target, "".join(lines))
    elif open_matches:
        raise Conflict("ambiguous duplicate task lines")
    elif not any(m["symbol"] == symbol and normalize(m["body"]) == normalize(new_body) for _, m in tasks):
        raise Conflict("no matching open task line")


def append_task(memex_dir: Path, payload: dict[str, Any]) -> None:
    target, text = read_note(memex_dir, payload["rel_path"])
    wanted = normalize(payload["raw_line"])
    if any(normalize(m["body"]) == wanted for line in text.splitlines() if (m := TASK_RE.match(line))):
        return
    separator = "\n" if text and not text.endswith("\n") else ""
    replace_file(target, f"{text}{separator}- [ ] {payload['raw_line']}\n")


def create_note(memex_dir: Path, payload: dict[str, Any]) -> None:
    target = in_vault(memex_dir, payload["rel_path"])
    allowed = any(target.is_relative_to(memex_dir.resolve() / rel_dir) for rel_dir in MEMEX_NOTE_DIRS)
    if not allowed or target.suffix != ".md" or (memex_dir / payload["rel_path"]).is_symlink():
        raise Conflict(f"a new note has to be a .md file below {' or '.join(MEMEX_NOTE_DIRS)}")
    if not target.exists():
        target.parent.mkdir(parents=True, exist_ok=True)
        replace_file(target, payload["content"])
    elif not target.is_file() or target.read_bytes() != payload["content"].encode():
        raise Conflict("note already exists with different content")


def remove_card(board_json: Path, pinboard: str, payload: dict[str, Any]) -> None:
    path = payload["path"]
    if not board_json.is_file():
        return
    if all(card["path"] != path for card in json.loads(board_json.read_text(encoding="utf-8"))["cards"]):
        return
    # Without a display (over ssh), the Wayland platform aborts before the program reads its arguments.
    env = {**os.environ, "QT_QPA_PLATFORM": "offscreen"}
    try:
        proc = subprocess.run([pinboard, "--remove", path], env=env, capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired as error:
        raise Postponed(str(error)) from error
    if proc.returncode == 0:
        return
    if "Unknown option" not in proc.stderr:
        raise Postponed(f"{pinboard}: {proc.stderr.strip()}")
    remove_card_from_file(board_json, path)


def remove_card_from_file(board_json: Path, path: str) -> None:
    """Stand in for a qml-media-pinboard without --remove. Delete this once flake.lock has one with it."""
    lock_path = board_json.with_name("board.lock")
    with lock_path.open("rb") if lock_path.exists() else contextlib.nullcontext() as lock:
        if lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise Postponed("the open board would overwrite the change; it needs --remove") from None
        board = json.loads(board_json.read_text(encoding="utf-8"))
        board["cards"] = [card for card in board["cards"] if card["path"] != path]
        replace_file(board_json, json.dumps(board, ensure_ascii=False, indent=4))


def apply_writebacks(
    writebacks: list[dict[str, Any]], appliers: dict[str, Callable[[dict[str, Any]], None]]
) -> list[dict[str, Any]]:
    results = []
    for writeback in writebacks:
        try:
            appliers[writeback["kind"]](writeback["payload"])
        except Conflict as conflict:
            results.append({"id": writeback["id"], "state": "conflict", "detail": str(conflict)})
        except (Postponed, OSError) as reason:
            print(f"writeback {writeback['id']} stays queued: {reason}", file=sys.stderr)
        else:
            results.append({"id": writeback["id"], "state": "applied", "detail": None})
    return results


def call_remote(host: str, *command: str, payload: Any = None) -> str:
    proc = subprocess.run(
        # ssh は引数を空白で連結してリモートのシェルに渡すため、quote が要る。
        ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", host, shlex.join(command)],
        input="" if payload is None else json.dumps(payload, ensure_ascii=False),
        text=True,
        capture_output=True,
        timeout=60,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"{shlex.join(command)} failed on {host}: {proc.stderr.strip()}")
    return proc.stdout


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync the pinboard and memex with the task queue of the Hermes host.")
    parser.add_argument("--no-sync", action="store_true", help="Write the local snapshot only, without ssh.")
    parser.add_argument(
        "--apply-writebacks-file",
        type=Path,
        metavar="PATH",
        help="First apply the writebacks of this file, and print the results.",
    )
    args = parser.parse_args()

    state_dir = Path(os.environ.get("STATE_DIR", Path.home() / ".local/state/hermes-task-collector")).expanduser()
    board_json = Path(os.environ.get("BOARD_JSON", Path.home() / ".local/state/qml-media-pinboard/board.json")).expanduser()
    memex_dir = Path(os.environ.get("MEMEX_DIR", Path.home() / "sagyo/memex")).expanduser()
    gemini_decide = os.environ.get("GEMINI_DECIDE_BIN", "gemini-decide")
    pinboard = os.environ.get("PINBOARD_BIN", "qml-media-pinboard")
    remote_host = "" if args.no_sync else os.environ.get("REMOTE_HOST", "").strip()

    if not memex_dir.is_dir():
        parser.error(f"MEMEX_DIR is not a directory: {memex_dir}")
    # An ssh command has no session environment, and the running board listens in this directory.
    runtime_dir = Path(f"/run/user/{os.getuid()}")
    if runtime_dir.is_dir():
        os.environ.setdefault("XDG_RUNTIME_DIR", str(runtime_dir))

    appliers = {
        "memex_status": lambda payload: set_status(memex_dir, payload),
        "memex_append_task": lambda payload: append_task(memex_dir, payload),
        "memex_create_note": lambda payload: create_note(memex_dir, payload),
        "pinboard_remove": lambda payload: remove_card(board_json, pinboard, payload),
    }

    state_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (state_dir / "collect.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)

        if args.apply_writebacks_file:
            writebacks = json.loads(args.apply_writebacks_file.read_text(encoding="utf-8"))["writebacks"]
            print(json.dumps({"results": apply_writebacks(writebacks, appliers)}, ensure_ascii=False))
        if remote_host:
            writebacks = json.loads(call_remote(remote_host, "hermes-task", "pending-writebacks", "--json"))["writebacks"]
            if writebacks:
                results = apply_writebacks(writebacks, appliers)
                call_remote(remote_host, "hermes-task", "ack-writebacks", payload={"results": results})

        snapshot = {
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "memex": collect_memex(memex_dir),
            "notes": collect_notes(memex_dir),
        }
        if board_json.is_file():
            snapshot["pinboard"] = collect_pinboard(board_json, state_dir, gemini_decide)
        replace_file(state_dir / "snapshot.json", json.dumps(snapshot, ensure_ascii=False, indent=2))
        if remote_host:
            call_remote(remote_host, "hermes-task", "ingest", payload=snapshot)
    return 0


if __name__ == "__main__":
    sys.exit(main())
