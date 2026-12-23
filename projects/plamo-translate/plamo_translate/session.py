"""Who reads the session, and what was said in it before, as context for the next translation."""

from collections.abc import Iterator
import json
import os
from pathlib import Path
import re

_COMMAND_ARGUMENTS = re.compile(r"<command-args>(.*?)</command-args>", re.DOTALL)


def read_by_user() -> bool:
    """Whether a person reads this session in the terminal or in T3 Code, and not a program that runs `claude -p`."""
    if os.environ.get("CLAUDE_CODE_ENTRYPOINT") not in ("cli", "t3-code"):
        return False
    # A `claude -p` that Claude runs in its shell inherits the entrypoint, but also this marker of that shell.
    started_with = Path(f"/proc/{os.environ['CLAUDE_PID']}/environ").read_bytes().split(b"\0")
    return b"CLAUDECODE=1" not in started_with


def _runtime_file(name: str) -> Path:
    # Conversations stay out of persistent storage. Only the user can read this directory.
    directory = Path(os.environ["XDG_RUNTIME_DIR"]) / "plamo-translate"
    directory.mkdir(mode=0o700, exist_ok=True)
    return directory / name


class Pairs:
    """The (English, Japanese) pairs of the session, oldest first."""

    def __init__(self, session_id: str):
        self._path = _runtime_file(f"{session_id}.jsonl")

    def load(self) -> list[tuple[str, str]]:
        if not self._path.exists():
            return []
        return [tuple(json.loads(line)) for line in self._path.read_text().splitlines()]

    def add(self, pairs: list[tuple[str, str]]) -> None:
        with self._path.open("a") as file:
            file.writelines(json.dumps(pair, ensure_ascii=False) + "\n" for pair in pairs)


def user_messages(transcript: str) -> Iterator[str]:
    """The messages that the user typed, newest first."""
    for line in reversed(Path(transcript).read_text().splitlines()):
        entry = json.loads(line)
        if entry.get("type") != "user" or entry.get("isMeta") or entry.get("isSidechain"):
            continue
        content = entry["message"]["content"]
        if isinstance(content, list):
            content = "\n".join(block["text"] for block in content if block["type"] == "text")
        if arguments := _COMMAND_ARGUMENTS.search(content):
            content = arguments[1]
        # The rest that starts with a tag, or with this bracket, was written by Claude Code.
        if content.strip() and not content.lstrip().startswith(("<", "[Request interrupted")):
            yield content.strip()


def open_fence(message_id: str, fence_after) -> str:
    """Return the code fence left open by the earlier parts of a streamed message, and save fence_after(it)."""
    path = _runtime_file(f"{message_id}.fence")
    fence = path.read_text() if path.exists() else ""
    if (after := fence_after(fence)) is None:
        path.unlink(missing_ok=True)
    else:
        path.write_text(after)
    return fence
