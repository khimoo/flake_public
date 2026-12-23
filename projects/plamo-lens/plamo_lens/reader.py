"""Find the paragraphs in a part of a screenshot, and the colors to draw over them."""

import os

import cv2
import numpy as np
from rapidocr import RapidOCR

from .blocks import Block, Line, join_lines


def _hex(bgr: np.ndarray) -> str:
    blue, green, red = (int(value) for value in bgr)
    return f"#{red:02x}{green:02x}{blue:02x}"


def _colors(pixels: np.ndarray) -> dict[str, str]:
    """Most of a text box is background. The text is what differs most from it."""
    pixels = pixels.reshape(-1, 3).astype(int)
    background = np.median(pixels, axis=0)
    distance = np.abs(pixels - background).sum(axis=1)
    text = np.median(pixels[distance >= np.quantile(distance, 0.99)], axis=0)
    # The strokes of small text are thin and pale. Japanese in that color is hard to read.
    if np.abs(text - background).sum() < 450 and np.ptp(text) < 60:
        text = np.full(3, 0 if background.mean() > 127 else 255)
    return {"background": _hex(background), "color": _hex(text)}


class Reader:
    def __init__(self, path: str):
        self._image = cv2.imread(path)
        self._engine = RapidOCR(params={
            "Global.log_level": "critical",
            # Text on a screen is upright.
            "Global.use_cls": False,
            # One thread for each core. With one for each hardware thread, reading takes longer.
            "EngineConfig.onnxruntime.intra_op_num_threads": max(1, (os.cpu_count() or 2) // 2),
        })

    def read(self, region: dict | None) -> list[tuple[Block, dict[str, str]]]:
        """Read a region, or the whole image without one."""
        if region is None:
            region = {"x": 0, "y": 0, "width": self._image.shape[1], "height": self._image.shape[0]}
        x, y = max(0, round(region["x"])), max(0, round(region["y"]))
        image = self._image[y : y + round(region["height"]), x : x + round(region["width"])]
        result = self._engine(image)
        lines = []
        for corners, text in zip(result.boxes if result.boxes is not None else (), result.txts or ()):
            (left, top), (right, bottom) = corners.min(axis=0), corners.max(axis=0)
            # Vertical text, such as the arXiv stamp on a paper, cannot be drawn over.
            if bottom - top > 2 * (right - left) and len(text) > 2:
                continue
            lines.append(Line(float(x + left), float(y + top), float(x + right), float(y + bottom), text))
        blocks = join_lines(lines)
        height, width = self._image.shape[:2]
        found = []
        for block in blocks:
            left, top, right, bottom = (int(value) for value in block.box)
            found.append((block, _colors(self._image[max(0, top) : min(height, bottom + 1), max(0, left) : min(width, right + 1)])))
        return found
