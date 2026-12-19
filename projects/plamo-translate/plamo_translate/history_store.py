"""SQLite store mapping translated Japanese replies (SHA-256) back to English originals.

Used by the ``llm_request`` middleware so follow-up turns replay English assistant messages to
Claude/OpenAI models while the UI and Hermes session DB keep the Japanese translation.
"""

from __future__ import annotations

import hashlib
import logging
import sqlite3
import time
from pathlib import Path

logger = logging.getLogger("plamo_translate.history")

_DEFAULT_DB_PATH = Path.home() / ".hermes" / "cache" / "plamo-translate" / "history_map.sqlite3"
_MAX_ROWS = 5000


def text_hash(text: str) -> str:
    return hashlib.sha256(text.strip().encode("utf-8")).hexdigest()


def _open(db_path: Path = _DEFAULT_DB_PATH) -> sqlite3.Connection:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(db_path), timeout=5.0)
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS translations (
            session_id TEXT NOT NULL,
            ja_hash TEXT NOT NULL,
            en_text TEXT NOT NULL,
            created_at REAL NOT NULL,
            PRIMARY KEY (session_id, ja_hash)
        )
        """
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_translations_hash ON translations(ja_hash, created_at DESC)"
    )
    return conn


def store_mapping(
    session_id: str,
    translated_ja: str,
    original_en: str,
    *,
    db_path: Path = _DEFAULT_DB_PATH,
) -> None:
    ja_norm = translated_ja.strip()
    en_norm = original_en.strip()
    if not ja_norm or not en_norm:
        return
    try:
        conn = _open(db_path)
        try:
            conn.execute(
                """
                INSERT INTO translations (session_id, ja_hash, en_text, created_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(session_id, ja_hash) DO UPDATE SET
                    en_text = excluded.en_text,
                    created_at = excluded.created_at
                """,
                (session_id or "", text_hash(ja_norm), original_en, time.time()),
            )
            conn.execute(
                """
                DELETE FROM translations
                WHERE rowid NOT IN (
                    SELECT rowid FROM translations ORDER BY created_at DESC LIMIT ?
                )
                """,
                (_MAX_ROWS,),
            )
            conn.commit()
        finally:
            conn.close()
    except Exception as exc:
        logger.warning("Failed to store English history mapping: %s", exc)


def lookup_english(
    session_id: str,
    translated_ja: str,
    *,
    db_path: Path = _DEFAULT_DB_PATH,
) -> str | None:
    ja_norm = translated_ja.strip()
    if not ja_norm or not db_path.is_file():
        return None
    h = text_hash(ja_norm)
    try:
        conn = _open(db_path)
        try:
            if session_id:
                row = conn.execute(
                    "SELECT en_text FROM translations WHERE session_id = ? AND ja_hash = ? LIMIT 1",
                    (session_id, h),
                ).fetchone()
                if row:
                    return str(row[0])
            row = conn.execute(
                "SELECT en_text FROM translations WHERE ja_hash = ? ORDER BY created_at DESC LIMIT 1",
                (h,),
            ).fetchone()
            return str(row[0]) if row else None
        finally:
            conn.close()
    except Exception as exc:
        logger.warning("Failed to lookup English history mapping: %s", exc)
        return None
