import os
from pathlib import Path
import subprocess
import tempfile


def main():
    state_home = Path(os.environ.get("XDG_STATE_HOME", ""))
    if not state_home.is_absolute():
        state_home = Path.home() / ".local" / "state"
    board = state_home / "qml-media-pinboard"
    notes = board / "notes"
    notes.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".ng-pin-", dir=board) as staging:
        draft = Path(staging) / "note.md"
        draft.touch()
        subprocess.run(["ng-pin-edit", str(draft)], check=True)
        if draft.read_text(encoding="utf-8").strip():
            draft.rename(notes / f"{Path(staging).name.removeprefix('.ng-pin-')}.md")


if __name__ == "__main__":
    main()
