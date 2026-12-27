from __future__ import annotations

import hashlib
import re
from collections import Counter

CLOSED_DATE = re.compile(r"\s*[✅❌]\s*\d{4}-\d{2}-\d{2}\s*$")
TASKS_TAIL = re.compile(
    r"(?:\s+(?:#[^\s#]+|[📅📆🗓⏳⌛🛫➕✅❌]\ufe0f?\s*\d{4}-\d{2}-\d{2}"
    r"|🔁\ufe0f?\s*[a-zA-Z0-9, !]+|[🏁🆔]\ufe0f?\s*\S+|⛔\ufe0f?\s*[\w,-]+|[⏫🔼🔽⏬🔺]\ufe0f?))+$"
)


def normalize_task_body(body: str) -> str:
    return " ".join(CLOSED_DATE.sub("", body).split())


def memex_keys(rel_path: str, bodies: list[str]) -> list[str]:
    seen: Counter[str] = Counter()
    keys = []
    for body in bodies:
        key = f"memex:{rel_path}:{hashlib.sha256(normalize_task_body(body).encode()).hexdigest()}"
        seen[key] += 1
        keys.append(key if seen[key] == 1 else f"{key}#{seen[key]}")
    return keys


def with_waiting_reason(raw_line: str, reason: str) -> str:
    match = TASKS_TAIL.search(raw_line)
    head, tail = (raw_line[: match.start()], raw_line[match.start() :]) if match else (raw_line, "")
    suffix = f"({reason})"
    if head.endswith(suffix):
        return raw_line
    return f"{head} {suffix}{tail}" if head else f"{suffix}{tail}"
