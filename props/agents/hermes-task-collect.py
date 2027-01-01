#!/usr/bin/env python3
from __future__ import annotations

import argparse
import fcntl
import hashlib
import itertools
import json
import os
import re
import shlex
import shutil
import sqlite3
import subprocess
import sys
import time
from collections.abc import Callable, Iterator
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from hermes_memex_format import CLOSED_DATE, memex_keys, normalize_task_body, with_waiting_reason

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

SQLITE_JOURNAL_MAGIC = bytes.fromhex("d9d505f920a163d7")
MAIL_QUESTIONS = {
    "is_task": {
        "type": "noul",
        "instructions": (
            "Does this email require an action, reply, payment, administrative procedure, or scheduling "
            "from the user (as opposed to a newsletter, promotion, receipt, or automatic notice)?"
        ),
    },
    "urgency": QUESTIONS["urgency"],
}

GLODA_THREADS = """
WITH targets AS (
  SELECT id FROM folderLocations
  WHERE indexingPriority = 50 OR name IN (SELECT value FROM json_each(:action_folders))
)
SELECT
  m.id, m.conversationID, m.date, m.headerMessageID, m.jsonAttributes,
  f.name AS folder,
  m.folderID IN (SELECT id FROM targets) AS in_target,
  f.indexingPriority = 60 OR EXISTS (
    SELECT 1 FROM messageAttributes a WHERE a.messageID = m.id AND a.attributeID = 54
  ) AS from_me,
  coalesce(t.c1subject, c.subject) AS subject,
  t.c3author AS author, t.c2attachmentNames AS attachments, t.c0body AS body
FROM messages m
JOIN folderLocations f ON f.id = m.folderID
JOIN conversations c ON c.id = m.conversationID
LEFT JOIN messagesText_content t ON t.docid = m.id
WHERE m.deleted = 0 AND f.name NOT IN ('Drafts', '下書き') AND m.conversationID IN (
  SELECT conversationID FROM messages
  WHERE deleted = 0 AND date >= :since AND folderID IN (SELECT id FROM targets)
)
ORDER BY m.conversationID, m.date, m.id
"""
ACTION_FOLDERS = "要対応,学校,選考,金"
AUTOMATIC_SENDER = re.compile(
    r"""(?i)(^|[<\s"'])(mailer-daemon|postmaster|noreply@github\.com|notifications@github\.com|no-reply@accounts\.google\.com)@?"""
)
DAY_US = 86_400 * 1_000_000
MAIL_ACTIVE_US = 180 * DAY_US
MAIL_NEW_US = 7 * DAY_US
MAIL_DECIDE_LIMIT = 15
MAIL_BODY_CHARS = 1600
MAIL_DETAIL_CHARS = 1500
MAIL_TITLE_CHARS = 140

TASK_RE = re.compile(r"^(?P<bullet>\s*-\s*)\[(?P<symbol>.)\]\s+(?P<body>.*\S)")
DUE_RE = re.compile(r"📅\s*(\d{4}-\d{2}-\d{2})")
SCHED_RE = re.compile(r"⏳\s*(\d{4}-\d{2}-\d{2})")
START_RE = re.compile(r"🛫\s*(\d{4}-\d{2}-\d{2})")
MEMEX_NOTE_DIRS = ("LifeState/Action", "LifeState/Admin")
MEMEX_SCAN_DIRS = (*MEMEX_NOTE_DIRS, "LifeLogs/Dailies", "LifeLogs/Reviews")
OPEN_SYMBOLS = " /ws"
NOTE_MAX_CHARS = 32768


class Conflict(Exception):
    pass


class Postponed(Exception):
    pass


def replace_file(path: Path, text: str) -> None:
    tmp = path.with_name(f".{path.name}.tmp")
    tmp.write_text(text, encoding="utf-8", newline="")
    if path.exists():
        shutil.copymode(path, tmp)
    tmp.replace(path)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def classify_input(
    gemini_decide: str, *, questions: dict[str, Any], file_path: Path | None = None, text: str | None = None
) -> dict[str, Any]:
    cmd = [gemini_decide, "batch", "--questions", json.dumps(questions, ensure_ascii=False)]
    if file_path is not None:
        cmd += ["--file", str(file_path)]
    proc = subprocess.run(cmd, input=text, capture_output=True, text=True, timeout=90)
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


def load_seen(state_dir: Path) -> dict[str, dict[str, Any]]:
    path = state_dir / "seen.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def save_seen(state_dir: Path, seen: dict[str, dict[str, Any]]) -> None:
    replace_file(state_dir / "seen.json", json.dumps(seen, ensure_ascii=False, indent=2))


def collect_pinboard(board_json: Path, state_dir: Path, gemini_decide: str) -> list[dict[str, Any]]:
    seen = load_seen(state_dir)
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
            result = classify_input(gemini_decide, questions=QUESTIONS, file_path=path)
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
        save_seen(state_dir, seen)

    return list(items.values())


def gloda_files(thunderbird_dir: Path, chosen: str | None) -> list[Path]:
    if chosen:
        path = Path(chosen).expanduser()
        return [path] if path.is_file() else []
    root = thunderbird_dir.resolve()
    return [
        path for path in thunderbird_dir.glob("*/global-messages-db.sqlite")
        if path.is_file() and path.resolve().is_relative_to(root)
    ]


def open_gloda(path: Path) -> sqlite3.Connection:
    # Thunderbird holds an exclusive lock for as long as it runs, so a reader that respects locks never gets in.
    return sqlite3.connect(f"{path.resolve().as_uri()}?immutable=1", uri=True, isolation_level=None)


def settled_version(path: Path) -> tuple[int, int]:
    """Without a lock, only the journal and the file itself show a write in progress."""
    try:
        with open(f"{path.resolve()}-journal", "rb") as journal:
            if journal.read(len(SQLITE_JOURNAL_MAGIC)) == SQLITE_JOURNAL_MAGIC:
                raise sqlite3.OperationalError("Thunderbird is writing the index")
    except FileNotFoundError:
        pass
    stat = path.stat()
    return stat.st_mtime_ns, stat.st_size


def has_messages(gloda: sqlite3.Connection) -> bool:
    return gloda.execute("SELECT EXISTS (SELECT 1 FROM messages)").fetchone()[0] == 1


def copy_gloda(paths: list[Path]) -> sqlite3.Connection | None:
    used = []
    for path in paths:
        with closing(open_gloda(path)) as gloda:
            if has_messages(gloda):
                used.append((path.stat().st_mtime, path.stat().st_size, path))
    if not used:
        return None
    copy = sqlite3.connect(":memory:")
    path = max(used)[-1]
    version = settled_version(path)
    with closing(open_gloda(path)) as gloda:
        gloda.backup(copy)
    if settled_version(path) != version:
        raise sqlite3.OperationalError("Thunderbird changed the index during the copy")
    copy.row_factory = sqlite3.Row
    copy.text_factory = lambda raw: raw.decode("utf-8", "replace")
    return copy


def mail_threads(gloda: sqlite3.Connection, action_folders: list[str], since: int) -> Iterator[list[sqlite3.Row]]:
    rows = gloda.execute(GLODA_THREADS, {"action_folders": json.dumps(action_folders), "since": since})
    for _, messages in itertools.groupby(rows, key=lambda message: message["conversationID"]):
        yield list(messages)


def unanswered(thread: list[sqlite3.Row]) -> sqlite3.Row | None:
    for message in reversed(thread):
        attributes = json.loads(message["jsonAttributes"] or "{}")
        from_me, replied_to = message["from_me"] or attributes.get("54"), attributes.get("60")
        if from_me:
            return None
        if message["in_target"]:
            return None if replied_to else message
    return None


def printable_line(text: str | None) -> str:
    return " ".join("".join(char if char.isprintable() else " " for char in text or "").split())


def mail_text(message: sqlite3.Row) -> str:
    head = {
        "From": printable_line(message["author"]),
        "Date": datetime.fromtimestamp(message["date"] / 1_000_000).date().isoformat(),
        "Folder": message["folder"],
        "Subject": printable_line(message["subject"]),
        "Attachments": printable_line(message["attachments"]),
    }
    body = "\n".join(line for raw in (message["body"] or "").splitlines() if (line := printable_line(raw)))
    return "\n".join(f"{name}: {value}" for name, value in head.items() if value) + f"\n\n{body[:MAIL_BODY_CHARS]}"


def collect_mail(
    gloda: sqlite3.Connection, action_folders: list[str], state_dir: Path, gemini_decide: str
) -> dict[str, list[Any]]:
    seen = load_seen(state_dir)
    now_us = int(time.time() * 1_000_000)
    unanswered_messages = [
        message
        for thread in mail_threads(gloda, action_folders, now_us - MAIL_ACTIVE_US)
        if (message := unanswered(thread)) is not None
    ]
    active_keys = [f"mail:{message['conversationID']}" for message in unanswered_messages]
    items: list[dict[str, Any]] = []
    budget = MAIL_DECIDE_LIMIT
    for message in sorted(unanswered_messages, key=lambda message: (message["date"], message["id"]), reverse=True):
        origin_key = f"mail:{message['conversationID']}"
        if message["date"] < seen.get(origin_key, {}).get("newest", 0):
            continue

        uid = message["headerMessageID"] or f"gloda:{message['id']}"
        entry = seen.get(f"mail-msg:{uid}")
        if entry is None:
            if message["date"] < now_us - MAIL_NEW_US:
                continue
            if AUTOMATIC_SENDER.search(message["author"] or ""):
                verdict = {"is_task": "no", "urgency": "later"}
            elif budget == 0:
                continue
            else:
                budget -= 1
                verdict = classify_input(gemini_decide, questions=MAIL_QUESTIONS, text=mail_text(message))
                if "error" in verdict:
                    print(f"a mail stays unclassified until the next run: {verdict['error']}", file=sys.stderr)
                    budget = 0
                    continue
            entry = {**verdict, "source_type": "email", "first_seen": datetime.now(timezone.utc).isoformat()}
            seen[f"mail-msg:{uid}"] = entry
            seen[origin_key] = {"newest": message["date"]}
            save_seen(state_dir, seen)
        if entry["is_task"] == "no":
            continue

        author = printable_line(message["author"])
        sender = author.partition("<")[0].strip(" \"'") or author.strip("<>")
        items.append({
            "origin_key": origin_key,
            "raw_line": uid,
            "ref_path": f"mid:{uid}" if message["headerMessageID"] else f"folder:{message['folder']}",
            "title": f"{sender}: {printable_line(message['subject'])}"[:MAIL_TITLE_CHARS],
            "detail": mail_text(message)[:MAIL_DETAIL_CHARS],
            "is_task": entry["is_task"],
            "urgency": entry["urgency"],
            "source_type": entry["source_type"],
        })
    return {"mail": items, "mail_active_keys": active_keys}


def raise_walk_error(error: OSError) -> None:
    raise error


def memex_files(memex_dir: Path, rel_dirs: tuple[str, ...]) -> Iterator[tuple[str, str, str]]:
    vault = memex_dir.resolve()
    for rel_dir in rel_dirs:
        root = memex_dir / rel_dir
        if not root.exists():
            continue
        found: list[Path] = []
        for dirpath, _, filenames in os.walk(root, onerror=raise_walk_error):
            for name in filenames:
                if name.endswith(".md"):
                    found.append(Path(dirpath) / name)
        for path in sorted(found):
            if path.is_file() and path.resolve().is_relative_to(vault):
                yield rel_dir, path.relative_to(memex_dir).as_posix(), path.read_bytes().decode("utf-8", "ignore")


def collect_memex(memex_dir: Path) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    for bucket, rel_path, text in memex_files(memex_dir, MEMEX_SCAN_DIRS):
        open_lines = [
            (m["symbol"], m["body"])
            for line in text.splitlines()
            if (m := TASK_RE.match(line)) and m["symbol"] in OPEN_SYMBOLS
        ]
        keys = memex_keys(rel_path, [body for _, body in open_lines])
        for (symbol, body), origin_key in zip(open_lines, keys):
            due_m = DUE_RE.search(body)
            sched_m = SCHED_RE.search(body)
            start_m = START_RE.search(body)
            items.append({
                "origin_key": origin_key,
                "ref_path": rel_path,
                "raw_line": body,
                "title": body,
                "bucket": bucket,
                "status": symbol,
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


def set_status(memex_dir: Path, payload: dict[str, Any]) -> None:
    target, text = read_note(memex_dir, payload["rel_path"])
    symbol, raw_line = payload["new_status"], payload["raw_line"]
    new_body = raw_line
    if symbol == "x":
        new_body = f"{CLOSED_DATE.sub('', raw_line)} ✅ {payload['done_date']}"
    elif symbol == "w":
        new_body = with_waiting_reason(raw_line, payload["wait_reason"])

    lines = text.splitlines(keepends=True)
    tasks = [(index, m) for index, line in enumerate(lines) if (m := TASK_RE.match(line))]
    open_matches = [
        (index, m) for index, m in tasks
        if m["symbol"] in OPEN_SYMBOLS and normalize_task_body(m["body"]) == normalize_task_body(raw_line)
    ]
    if len(open_matches) == 1:
        index, m = open_matches[0]
        line_end = lines[index][len(lines[index].rstrip()):].lstrip(" \t")
        lines[index] = f"{m['bullet']}[{symbol}] {new_body}{line_end}"
        replace_file(target, "".join(lines))
    elif open_matches:
        raise Conflict("ambiguous duplicate task lines")
    elif not any(m["symbol"] == symbol and normalize_task_body(m["body"]) == normalize_task_body(new_body) for _, m in tasks):
        raise Conflict("no matching open task line")


def append_task(memex_dir: Path, payload: dict[str, Any]) -> None:
    target, text = read_note(memex_dir, payload["rel_path"])
    wanted = normalize_task_body(payload["raw_line"])
    if any(normalize_task_body(m["body"]) == wanted for line in text.splitlines() if (m := TASK_RE.match(line))):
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
    try:
        proc = subprocess.run([pinboard, "--remove", path], capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired as error:
        raise Postponed(str(error)) from error
    if proc.returncode != 0:
        raise Postponed(f"{pinboard}: {proc.stderr.strip()}")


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
    parser = argparse.ArgumentParser(description="Sync the pinboard, memex and mail with the task queue of the Hermes host.")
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
    thunderbird_dir = Path(os.environ.get("THUNDERBIRD_DIR", Path.home() / ".thunderbird")).expanduser()
    action_folders = os.environ.get("THUNDERBIRD_ACTION_FOLDERS", ACTION_FOLDERS).split(",")
    gemini_decide = os.environ.get("GEMINI_DECIDE_BIN", "gemini-decide")
    pinboard = os.environ.get("PINBOARD_BIN", "qml-media-pinboard")
    remote_host = "" if args.no_sync else os.environ.get("REMOTE_HOST", "").strip()

    if not memex_dir.is_dir():
        parser.error(f"MEMEX_DIR is not a directory: {memex_dir}")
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
        try:
            if gloda := copy_gloda(gloda_files(thunderbird_dir, os.environ.get("THUNDERBIRD_GLODA_DB"))):
                snapshot |= collect_mail(gloda, action_folders, state_dir, gemini_decide)
        except sqlite3.Error as error:
            print(f"the mail tasks stay as they are: {error}", file=sys.stderr)
        replace_file(state_dir / "snapshot.json", json.dumps(snapshot, ensure_ascii=False, indent=2))
        if remote_host:
            call_remote(remote_host, "hermes-task", "ingest", payload=snapshot)
    return 0


if __name__ == "__main__":
    sys.exit(main())
