"""Join the lines that the text reader found into paragraphs."""

from dataclasses import dataclass
import re

_JAPANESE_END = re.compile(r"[\u3000-\u30ff\u4e00-\u9fff\uff00-\uffef]$")
_JAPANESE_START = re.compile(r"[\u3000-\u30ff\u4e00-\u9fff\uff00-\uffef]")


@dataclass(frozen=True)
class Line:
    left: float
    top: float
    right: float
    bottom: float
    text: str

    @property
    def height(self) -> float:
        return self.bottom - self.top


@dataclass(frozen=True)
class Block:
    lines: tuple[Line, ...]

    @property
    def box(self) -> tuple[float, float, float, float]:
        return (
            min(line.left for line in self.lines),
            min(line.top for line in self.lines),
            max(line.right for line in self.lines),
            max(line.bottom for line in self.lines),
        )

    @property
    def line_height(self) -> float:
        return sorted(line.height for line in self.lines)[len(self.lines) // 2]

    @property
    def text(self) -> str:
        text = self.lines[0].text
        for line in self.lines[1:]:
            if re.search(r"[a-z]-$", text) and line.text[:1].islower():
                text = text[:-1] + line.text
            elif _JAPANESE_END.search(text) and _JAPANESE_START.match(line.text):
                text += line.text
            else:
                text = f"{text} {line.text}"
        # PLaMo reads a sentence in capitals, as in comics, as a name or a heading.
        if len(text.split()) > 3 and text.isupper():
            text = re.sub(r"(^|[.!?…]\s+)([a-z])", lambda m: m[1] + m[2].upper(), text.lower())
            text = re.sub(r"\bi\b", "I", text)
        return text


def _continues(paragraph: list[Line], below: Line) -> bool:
    above = paragraph[-1]
    height = min(above.height, below.height)
    if max(above.height, below.height) > 1.35 * height:
        return False
    if not -0.5 * height < below.top - above.bottom < 0.8 * height:
        return False
    # A heading, such as "Abstract", is much shorter than the paragraph below it.
    if above.right - above.left < 0.4 * (below.right - below.left) and re.match(r"[A-Z][a-z]", below.text):
        return False
    overlap = min(above.right, below.right) - max(above.left, below.left)
    if overlap < 0.5 * min(above.right - above.left, below.right - below.left):
        return False
    # An indent starts a paragraph. In centered text the left edge moves too, but then the right edge moves back.
    indent = below.left - above.left
    return not (0.8 * height < indent < 4 * height and below.right > max(line.right for line in paragraph) - height)


def join_lines(lines: list[Line]) -> list[Block]:
    """The paragraphs from top to bottom."""
    paragraphs: list[list[Line]] = []
    for line in sorted(lines, key=lambda line: (line.top, line.left)):
        # Columns have several open paragraphs at the same height. The nearest line above decides.
        above = [paragraph for paragraph in paragraphs if _continues(paragraph, line)]
        if above:
            max(above, key=lambda paragraph: paragraph[-1].bottom).append(line)
        else:
            paragraphs.append([line])
    return [Block(tuple(paragraph)) for paragraph in paragraphs]
