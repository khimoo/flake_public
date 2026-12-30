"""Prepare text for the translation."""

import re
from statistics import median
import unicodedata

# The usual width of a column or a mail. Longer lines are whole paragraphs.
_MAX_WRAPPED = 120


def _is_wrapped(line: str, below: str, width: float) -> bool:
    """True if the line ends only because the page does, as in text from a PDF."""
    if below[:1].islower():
        return True
    return (
        len(line) >= 0.75 * width
        and not re.search(r"[.!?:][\"'”’)\]]*$", line)
        and not re.match(r"[-*•–]\s", below)
    )


def unwrap(text: str) -> str:
    """Join the lines of each English paragraph."""
    text = text.replace("\r\n", "\n").replace("\u00ad", "")
    text = re.sub("[\ufb00-\ufb06]", lambda ligature: unicodedata.normalize("NFKC", ligature[0]), text)
    paragraphs = []
    for paragraph in re.split(r"\n\s*\n", text.strip()):
        lines = [line.rstrip() for line in paragraph.split("\n")]
        # The median, because some PDF readers join hyphenated lines to long ones.
        width = median(map(len, lines))
        # Every line of a list or a menu starts like a sentence.
        if width > _MAX_WRAPPED or not any(line[:1].islower() for line in lines[1:]):
            paragraphs.append("\n".join(lines))
            continue
        joined = lines[0]
        for line, below in zip(lines, lines[1:]):
            if not _is_wrapped(line, below, width):
                joined += "\n" + below
            elif re.search(r"[a-z]-$", line) and below[:1].islower():
                joined = joined[:-1] + below
            else:
                joined += " " + below
        paragraphs.append(joined)
    return "\n\n".join(paragraphs)


def split_parts(text: str, min_chars: int) -> list[str]:
    """Parts that end with a line or a sentence, each at least min_chars long except the last. Joined, they are the text."""
    parts = [""]
    for piece in re.split(r"(?<=\n)(?=[^\n])|(?<=[.!?] )(?=[A-Z])|(?<=[。！？])(?=[^\n。！？」』）])", text):
        if len(parts[-1]) >= min_chars:
            parts.append(piece)
        else:
            parts[-1] += piece
    return parts
