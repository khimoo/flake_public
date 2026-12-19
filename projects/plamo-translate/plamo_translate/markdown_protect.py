"""Protect code blocks, inline code, URLs, and Hermes directives during translation."""

from __future__ import annotations

import re
from dataclasses import dataclass

_FENCED_CODE_RE = re.compile(r"(^|\n)(`{3,}|~{3,})[^\n]*\n[\s\S]*?\n\2[ \t]*(?=\n|$)")
_HERMES_LINE_RE = re.compile(r"(?m)^(?:MEDIA:|::[a-zA-Z0-9_-]+\{[^\n]*\})[^\n]*$")
_INLINE_CODE_RE = re.compile(r"(`+)([^`\n]+?)\1")
_MD_LINK_RE = re.compile(r"(\[[^\]\n]+\])\(([^)\s]+)\)")
_BARE_URL_RE = re.compile(r"https?://[^\s<>()\[\]\"']+")

_JA_CHAR_RE = re.compile(r"[\u3040-\u309f\u30a0-\u30ff\u4e00-\u9fff]")
_LATIN_CHAR_RE = re.compile(r"[A-Za-z]")


@dataclass
class ProtectedText:
    masked: str
    tokens: dict[str, str]


def protect_markdown(text: str) -> ProtectedText:
    """Replace non-translatable spans with opaque ASCII-safe placeholder tokens."""
    tokens: dict[str, str] = {}

    def _stash(value: str) -> str:
        key = f"[[PLAMO_KEEP_{len(tokens):04d}]]"
        tokens[key] = value
        return key

    out = text

    def _repl_fenced(m: re.Match[str]) -> str:
        lead = m.group(1)
        body = m.group(0)[len(lead):]
        return lead + _stash(body)

    out = _FENCED_CODE_RE.sub(_repl_fenced, out)
    out = _HERMES_LINE_RE.sub(lambda m: _stash(m.group(0)), out)
    out = _INLINE_CODE_RE.sub(lambda m: _stash(m.group(0)), out)
    out = _MD_LINK_RE.sub(lambda m: f"{m.group(1)}({_stash(m.group(2))})", out)
    out = _BARE_URL_RE.sub(lambda m: _stash(m.group(0)), out)

    return ProtectedText(masked=out, tokens=tokens)


def restore_markdown(translated: str, tokens: dict[str, str]) -> tuple[str, list[str]]:
    """Restore placeholders and return ``(restored_text, missing_keys)``."""
    missing: list[str] = []
    out = translated
    # Restore in reverse order in case nested placeholders ever appear.
    for key in reversed(list(tokens.keys())):
        if key not in out:
            missing.append(key)
            continue
        out = out.replace(key, tokens[key])
    return out, missing


def looks_already_japanese(masked_text: str) -> bool:
    """True when prose (with code/URLs already stripped) is predominantly Japanese."""
    stripped = re.sub(r"\[\[PLAMO_KEEP_\d{4}\]\]", "", masked_text)
    ja = len(_JA_CHAR_RE.findall(stripped))
    latin = len(_LATIN_CHAR_RE.findall(stripped))
    if ja == 0 and latin == 0:
        return True  # pure symbols / placeholders only — nothing to translate
    if latin < 12 and ja >= 4:
        return True
    total = ja + latin
    return total > 0 and (ja / total) >= 0.30


def split_chunks(text: str, max_chars: int) -> list[str]:
    """Split long markdown text on blank-line boundaries so each chunk fits context."""
    if len(text) <= max_chars:
        return [text]
    paragraphs = re.split(r"(\n\n+)", text)
    chunks: list[str] = []
    buf = ""
    for part in paragraphs:
        if buf and len(buf) + len(part) > max_chars:
            chunks.append(buf)
            buf = part.lstrip("\n") if part.startswith("\n") else part
        else:
            buf += part
    if buf:
        chunks.append(buf)
    # Fallback hard split if a single paragraph exceeds max_chars
    final: list[str] = []
    for chunk in chunks:
        if len(chunk) <= max_chars:
            final.append(chunk)
        else:
            lines = chunk.splitlines(keepends=True)
            cur = ""
            for line in lines:
                if cur and len(cur) + len(line) > max_chars:
                    final.append(cur)
                    cur = line
                else:
                    cur += line
            if cur:
                final.append(cur)
    return final
