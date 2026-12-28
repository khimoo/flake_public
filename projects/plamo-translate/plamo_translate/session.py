"""Who reads the session, and what was said in it before, as context for the next translation."""

from collections.abc import Iterator
from contextlib import closing, contextmanager
import os
from pathlib import Path
import sqlite3


def read_by_user() -> bool:
    """Whether a person reads this session in the terminal, T3 Code or Hermes, and not a program that runs `claude -p`."""
    if os.environ.get("CLAUDE_CODE_ENTRYPOINT") not in ("cli", "t3-code", "hermes-agent"):
        return False
    # A `claude -p` that Claude runs in its shell inherits the entrypoint, but also this marker of that shell.
    started_with = Path(f"/proc/{os.environ['CLAUDE_PID']}/environ").read_bytes().split(b"\0")
    return b"CLAUDECODE=1" not in started_with


def _runtime_file(name: str) -> Path:
    # Conversations stay out of persistent storage. Only the user can read this directory.
    directory = Path(os.environ["XDG_RUNTIME_DIR"]) / "plamo-translate"
    directory.mkdir(mode=0o700, exist_ok=True)
    return directory / name


class Conversation:
    """What was said in the session so far."""

    def __init__(self, session_id: str):
        self._path = _runtime_file(f"{session_id}.db")

    @contextmanager
    def _database(self) -> Iterator[sqlite3.Connection]:
        # Claude Code runs hooks in parallel, so one can read while another writes.
        with closing(sqlite3.connect(self._path)) as database, database:
            database.execute("CREATE TABLE IF NOT EXISTS said (text TEXT)")
            database.execute("CREATE TABLE IF NOT EXISTS pairs (english TEXT, japanese TEXT)")
            yield database

    def said(self) -> list[str]:
        """The messages of the user, newest first."""
        with self._database() as database:
            return [text for text, in database.execute("SELECT text FROM said ORDER BY rowid DESC")]

    def add_said(self, text: str) -> None:
        with self._database() as database:
            database.execute("INSERT INTO said VALUES (?)", (text,))

    def pairs(self) -> list[tuple[str, str]]:
        """The (English, Japanese) pairs, oldest first."""
        with self._database() as database:
            return database.execute("SELECT english, japanese FROM pairs ORDER BY rowid").fetchall()

    def add_pairs(self, pairs: list[tuple[str, str]]) -> None:
        with self._database() as database:
            database.executemany("INSERT INTO pairs VALUES (?, ?)", pairs)


def open_fence(message_id: str, fence_after) -> str:
    """Return the code fence left open by the earlier parts of a streamed message, and save fence_after(it)."""
    path = _runtime_file(f"{message_id}.fence")
    fence = path.read_text() if path.exists() else ""
    if (after := fence_after(fence)) is None:
        path.unlink(missing_ok=True)
    else:
        path.write_text(after)
    return fence
