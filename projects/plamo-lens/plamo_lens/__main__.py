"""Read and translate one image or text for a window.

Arguments: the target language, "ja" or "en", and the source: "screen", "image" or "text", with its file. For "screen", the line on
stdin is the region of the image, {"x", "y", "width", "height"} in pixels. Each line on stdout is {"blocks": [...]}, {"index", "text"}
for the translation of a block so far, or {"note"} to show in the window. SIGTERM cancels the translation."""

from concurrent.futures import Future
from contextlib import ExitStack
import fcntl
from http.client import HTTPException
import json
import logging
import os
from pathlib import Path
import signal
import sys
import threading
import time

from plamo_translate.markdown import needs_translation
from plamo_translate.queue_client import CPU_PORT, Server, TranslationError, translation_lease
from plamo_translate.translate import Translator

from .text import split_parts, unwrap

# A window must not hold the server for longer.
_TIME_LIMIT = 180
# A long paragraph appears in parts of about this length, which take 2 to 3 seconds each on the GPU.
_PART_CHARS = 200
# The language of the original, for each target.
_NAMES = {"ja": "英語", "en": "日本語"}


class Lease:
    """Asks for the translation server in the background, so that it starts while the user selects a region."""

    def __init__(self):
        self._stack = ExitStack()
        self._server: Future[Server] = Future()
        threading.Thread(target=self._enter, daemon=True).start()

    def _enter(self) -> None:
        try:
            # The windows take turns. Without this, the second one would go to the CPU, because the first has the GPU.
            turn = self._stack.enter_context(open(Path(os.environ["XDG_RUNTIME_DIR"]) / "plamo-lens-turn.lock", "w"))
            fcntl.flock(turn, fcntl.LOCK_EX)
            self._server.set_result(self._stack.enter_context(translation_lease()))
        except (OSError, HTTPException, TranslationError) as error:
            self._server.set_exception(TranslationError(str(error)))

    def server(self) -> Server:
        return self._server.result()

    def close(self) -> None:
        self._stack.close()


def _emit(**message) -> None:
    print(json.dumps(message, ensure_ascii=False), flush=True)


def _translate(texts: list[str], target: str, lease: Lease) -> None:
    _emit(note="PLaMo の準備中…")
    try:
        server = lease.server()
        _emit(note="GPU が使用中なので、CPU で翻訳中…" if server.port == CPU_PORT else "翻訳中…")
        translator = Translator(server, time.monotonic() + _TIME_LIMIT, [], [], target)
        failed = 0
        for index, text in enumerate(texts):
            shown = ""
            for part in split_parts(text, _PART_CHARS):
                translation = translator.markdown(part)
                if translation != part:
                    # Only English has a space between sentences.
                    space = " " if target == "en" and part[-1:] in "。！？" else ""
                    translation = translation.rstrip(" ") + space
                # Names and addresses stay as they are.
                elif needs_translation(part, target) and (target == "en" or len(part.split()) > 3):
                    failed += 1
                shown += translation
                if shown != text:
                    _emit(index=index, text=shown)
        _emit(note=f"{failed} か所は訳せませんでした" if failed else "")
    except TranslationError as error:
        logging.warning("%s", error)
        _emit(note="翻訳サーバにつながりません")
    finally:
        # The GPU queue keeps the server warm only after a proper end.
        lease.close()


def _image(path: str, target: str, whole: bool) -> None:
    lease = Lease()
    # Text does not need the reader, which takes a second to load.
    from .reader import Reader

    reader = Reader(path)
    region = None
    if not whole and not (region := sys.stdin.readline()):
        return
    # Icons are often read as one or two letters.
    min_letters = 3 if target == "ja" else 2
    blocks = [
        (block, colors)
        for block, colors in reader.read(json.loads(region) if region else None)
        if needs_translation(block.text, target) and sum(map(str.isalpha, block.text)) >= min_letters
    ]
    _emit(blocks=[{"box": block.box, "lineHeight": block.line_height, **colors} for block, colors in blocks])
    if blocks:
        _translate([block.text for block, _ in blocks], target, lease)
    else:
        lease.close()
        _emit(note=f"{_NAMES[target]}の文字が見つかりません")


def _text(path: str, target: str) -> None:
    text = unwrap(Path(path).read_text(errors="replace"))
    parts = split_parts(text, _PART_CHARS)
    _emit(blocks=[{"original": part} for part in parts])
    if needs_translation(text, target):
        _translate(parts, target, Lease())
    else:
        _emit(note=f"{_NAMES[target]}の文章がありません")


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="plamo-lens: %(message)s")
    # The finally blocks run, so that the server stays warm for the next translation.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit())
    target, source, path = sys.argv[1:]
    if source == "text":
        _text(path, target)
    else:
        _image(path, target, whole=source == "image")


if __name__ == "__main__":
    main()
