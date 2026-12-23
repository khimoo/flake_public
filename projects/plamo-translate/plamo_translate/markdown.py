"""Find the prose in a Markdown reply, and hide the parts of it that must stay as they are."""

from collections.abc import Iterator
import re

_FENCE = re.compile(r"\s*(`{3,}|~{3,})")
_INLINE_CODE = re.compile(r"(`+)([^`\n]+?)\1")
_LINK_TARGET = re.compile(r"(?<=\]\()[^)\s]+(?=\))")
_URL = re.compile(r"https?://[^\s<>()\[\]\"']+")
_KEPT = re.compile(r"\[\[PLAMO_KEEP_\d{4}\]\]")
_JAPANESE = re.compile(r"[\u3040-\u30ff\u4e00-\u9fff]")
_LATIN = re.compile(r"[A-Za-z]")


def split_code(text: str, fence: str = "") -> tuple[list[tuple[bool, str]], str]:
    """Split into (is_code, text) runs. fence is the code fence still open before the text, and is returned
    for the text that follows."""
    runs: list[tuple[bool, str]] = []

    def add(is_code: bool, line: str) -> None:
        if runs and runs[-1][0] == is_code:
            runs[-1] = (is_code, runs[-1][1] + line)
        else:
            runs.append((is_code, line))

    for line in text.splitlines(keepends=True):
        if fence:
            add(True, line)
            mark = line.strip()
            if len(mark) >= len(fence) and set(mark) == {fence[0]}:
                fence = ""
        elif match := _FENCE.match(line):
            add(True, line)
            fence = match[1]
        else:
            add(False, line)
    return runs, fence


def split_chunks(text: str, max_chars: int) -> Iterator[str]:
    """Split at blank lines, or at line ends inside a paragraph that is too long. Joining the chunks gives the text."""
    chunk = ""
    for paragraph in re.split(r"(?<=\n\n)(?=[^\n])", text):
        for part in [paragraph] if len(paragraph) <= max_chars else paragraph.splitlines(keepends=True):
            if chunk and len(chunk) + len(part) > max_chars:
                yield chunk
                chunk = ""
            chunk += part
    if chunk:
        yield chunk


def protect(text: str) -> tuple[str, list[str]]:
    """Replace inline code, link targets and URLs with placeholders."""
    kept: list[str] = []

    def keep(match: re.Match[str]) -> str:
        kept.append(match[0])
        return f"[[PLAMO_KEEP_{len(kept) - 1:04d}]]"

    for pattern in (_INLINE_CODE, _LINK_TARGET, _URL):
        text = pattern.sub(keep, text)
    return text, kept


def restore(text: str, kept: list[str]) -> str | None:
    """Put the kept parts back. None if the translation lost one of them."""
    # A later part can contain the placeholder of an earlier one, such as code inside a link target.
    for index in reversed(range(len(kept))):
        placeholder = f"[[PLAMO_KEEP_{index:04d}]]"
        if placeholder not in text:
            return None
        text = text.replace(placeholder, kept[index])
    return text


def needs_translation(protected: str, target: str = "ja") -> bool:
    """False for prose that is in the target language already, and for text without words."""
    prose = _KEPT.sub("", protected)
    japanese, latin = len(_JAPANESE.findall(prose)), len(_LATIN.findall(prose))
    if target == "en":
        return japanese > 0
    return latin > 0 and japanese < 0.3 * (japanese + latin)
