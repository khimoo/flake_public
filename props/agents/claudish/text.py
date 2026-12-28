"""Rewrite the text on stdin with claudish. Fails, and prints nothing, when there is no complete rewrite."""

import os
from pathlib import Path
import re
import subprocess
import sys

from plamo_translate.markdown import protect, restore, split_code


def main() -> int:
    if Path.home().joinpath(".claude", "claudish-off").exists():
        return 1
    blocks: list[str] = []
    prose = ""
    for is_code, run in split_code(sys.stdin.read())[0]:
        if is_code:
            prose += f"[[CODE_{len(blocks)}]]\n"
            blocks.append(run.removesuffix("\n"))
        else:
            prose += run
    # The model changes commands now and then, although claudish tells it not to.
    hidden, kept = protect(prose)
    done = subprocess.run(["bash", Path(os.environ["CLAUDISH_SOURCE"], "claudish-md.sh")], input=hidden,
                          stdout=subprocess.PIPE, text=True)
    # The model does not see that a placeholder holds its own backticks, and adds some.
    text = restore(re.sub(r"`+(\[\[\w+\]\])`+", r"\1", done.stdout), kept)
    if done.returncode or text is None or any(text.count(f"[[CODE_{index}]]") != 1 for index in range(len(blocks))):
        return 1
    for index, block in enumerate(blocks):
        text = text.replace(f"[[CODE_{index}]]", block)
    sys.stdout.write(text.rstrip("\n"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
