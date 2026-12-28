"""Claude Code hook: rewrite what Claude writes to the user with claudish, or with PLaMo while the user has chosen it."""

import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import uuid

from plamo_translate.session import read_by_user
from plamo_translate.tools import TOOLS

CLAUDISH = Path(os.environ["CLAUDISH_SOURCE"])
# `claude-translator` creates it.
PLAMO_CHOSEN = Path.home() / ".claude" / "translator-plamo"


class ChosePlamo(Exception):
    """The user chose PLaMo while the text waited for the GPU."""


def _output(text: str) -> dict:
    return json.loads(text)["hookSpecificOutput"] if text else {}


def _plamo(event: dict) -> dict:
    done = subprocess.run(["plamo-translate-hook"], input=json.dumps(event), stdout=subprocess.PIPE, text=True)
    return _output(done.stdout)


def _question(transcript: str | None) -> str:
    """The transcript, reduced to the last thing that the user wrote."""
    if not transcript or not Path(transcript).is_file():
        return ""
    last = ""
    with open(transcript) as lines:
        for line in lines:
            # Claude Code may still be writing the last line.
            entry = json.loads(line) if '"user"' in line and line.endswith("\n") else {}
            # Claude Code writes these as the user, and claudish would tell Gemma that the user asked them.
            automatic = (entry.get("isMeta") or entry.get("isCompactSummary")
                         or (entry.get("origin") or {}).get("kind") == "task-notification")
            if entry.get("type") == "user" and isinstance(entry["message"]["content"], str) and not automatic:
                last = line
    return last


def _claudish(event: dict, **env: str) -> dict:
    if not event["final"]:
        return _run_claudish(event, env)
    with tempfile.NamedTemporaryFile("w") as question:
        question.write(_question(event.get("transcript_path")))
        question.flush()
        return _run_claudish(event | {"transcript_path": question.name}, env)


def _run_claudish(event: dict, env: dict[str, str]) -> dict:
    # A session of its own, so that the signal also reaches the curl that waits for the GPU.
    with subprocess.Popen(["bash", CLAUDISH / "rewrite.sh"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, start_new_session=True, env=os.environ | env) as process:
        sent = json.dumps(event)
        try:
            while True:
                try:
                    return _output(process.communicate(sent, timeout=0.5)[0])
                except subprocess.TimeoutExpired:
                    sent = None
                if event["final"] and PLAMO_CHOSEN.exists():
                    raise ChosePlamo
        finally:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)


def _message(event: dict) -> dict:
    # A subagent writes to Claude, not to the user.
    if "agent_id" in event:
        return {}
    # claudish keeps the parts of a streamed message here and shows nothing until the last one.
    parts = Path(os.environ["TMPDIR"], "claudish-to-english", event["session_id"], event["message_id"])
    if PLAMO_CHOSEN.exists() and not parts.exists():
        return _plamo(event)
    whole = "".join(part.read_text() for part in sorted(parts.glob("*.part"))) + event["delta"]
    try:
        return _claudish(event)
    except ChosePlamo:
        shutil.rmtree(parts, ignore_errors=True)
        return {"displayContent": whole} | _plamo(event | {"index": 0, "delta": whole})


def _rewrite(event: dict, text: str) -> str:
    message = {"hook_event_name": "MessageDisplay", "message_id": uuid.uuid4().hex, "index": 0, "final": True, "delta": text}
    # The notice about a failed rewrite would become part of a choice.
    return _claudish(event | message, CLAUDISH_NOTICE="0").get("displayContent", text)


def _rewrite_all(event: dict, texts: list[str]) -> list[str]:
    if len(texts) > 1:
        # Together, because a short choice is ambiguous without its question.
        numbered = _rewrite(event, "\n\n".join(f"[{number}] {text}" for number, text in enumerate(texts, 1)))
        _, *found = re.split(r"^\[(\d+)\]", numbered, flags=re.MULTILINE)
        if found[::2] == [str(number) for number in range(1, len(texts) + 1)]:
            return [text.strip() for text in found[1::2]]
    return [_rewrite(event, text) for text in texts]


def _tool(event: dict) -> dict:
    if PLAMO_CHOSEN.exists():
        return _plamo(event)
    translate_input = TOOLS[event["tool_name"]]
    texts = []
    translate_input(event["tool_input"], lambda text: texts.append(text) or text)
    try:
        rewritten = dict(zip(texts, _rewrite_all(event, texts)))
    except ChosePlamo:
        return _plamo(event)
    return {"updatedInput": event["tool_input"] | translate_input(event["tool_input"], rewritten.__getitem__)}


def main() -> None:
    if not read_by_user():
        return
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    event = json.load(sys.stdin)
    name = event["hook_event_name"]
    if name == "SessionStart":
        if PLAMO_CHOSEN.exists():
            print(json.dumps({"systemMessage": "PLaMo translates the replies. Run `claude-translator gemma` to go back to Gemma."}))
        else:
            subprocess.run(["bash", CLAUDISH / "session-notice.sh"], input="", text=True)
        return
    output = {"MessageDisplay": _message, "PreToolUse": _tool}[name](event)
    if output:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": name} | output}, ensure_ascii=False))


if __name__ == "__main__":
    main()
