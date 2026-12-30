"""Claude Code hook: choose who puts what Claude writes to the user into Japanese, claudish or PLaMo.

CLAUDISH_HOOK and PLAMO_HOOK are Claude Code hooks too. Each gets the event as it came. Without PLAMO_HOOK, claudish gets
everything."""

from collections.abc import Callable
import json
import os
from pathlib import Path
import signal
import subprocess
import sys

from claude_tools import SEND_TO_USER

CLAUDISH = os.environ["CLAUDISH_HOOK"]
PLAMO = os.environ.get("PLAMO_HOOK")
# `claude-translator` creates it.
PLAMO_CHOSEN = Path.home() / ".claude" / "translator-plamo"

INSTRUCTIONS = f"""\
A hook translates what you write to the user from English into Japanese before the user sees it. You and the transcript keep your English replies.

- Write every reply, every progress note, and the input of AskUserQuestion and {SEND_TO_USER} in English, even though the user writes in Japanese. Do not translate them yourself.
- Write complete sentences. Put code, commands, paths and identifiers in backticks or fenced blocks, which the hook leaves as they are.
- The answer to AskUserQuestion comes back in Japanese.
- The hook translates nothing else. Write files, commit messages and text for other tools in the language they would otherwise have. Quote or draft Japanese text as Japanese.
- If the user asks you to stop translating, reply in Japanese for the rest of the session. The hook shows Japanese as it is.
"""


def read_by_user() -> bool:
    """Whether a person reads this session in the terminal, T3 Code or Hermes, and not a program that runs `claude -p`."""
    if os.environ.get("CLAUDE_CODE_ENTRYPOINT") not in ("cli", "t3-code", "hermes-agent"):
        return False
    # A `claude -p` that Claude runs in its shell inherits the entrypoint, but also this marker of that shell.
    started_with = Path(f"/proc/{os.environ['CLAUDE_PID']}/environ").read_bytes().split(b"\0")
    return b"CLAUDECODE=1" not in started_with


def _plamo_chosen() -> bool:
    return PLAMO is not None and PLAMO_CHOSEN.exists()


def _run(hook: str, event: dict, stop: Callable[[], bool] = lambda: False) -> dict | None:
    """The output of the hook. None if stop() became true before the hook ended."""
    with subprocess.Popen([hook], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as process:
        sent = json.dumps(event)
        try:
            while True:
                try:
                    output, _ = process.communicate(sent, timeout=0.5)
                    return json.loads(output) if output else {}
                except subprocess.TimeoutExpired:
                    sent = None
                if stop():
                    return None
        finally:
            process.terminate()


def _show(event: dict, for_plamo: dict) -> dict:
    """claudish can wait for the GPU for hours. PLaMo takes over as soon as the user chooses it."""
    if _plamo_chosen() or (output := _run(CLAUDISH, event, _plamo_chosen)) is None:
        output = _run(PLAMO, for_plamo)
    return output


def _start(event: dict) -> dict:
    if _plamo_chosen():
        notice = {"systemMessage": "PLaMo translates the replies. Run `claude-translator gemma` to go back to Gemma."}
    else:
        notice = _run(CLAUDISH, event)
    return notice | {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": INSTRUCTIONS}}


def _said(event: dict) -> dict:
    return _run(PLAMO, event)


def _message(event: dict) -> dict:
    # A subagent writes to Claude, not to the user.
    if "agent_id" in event:
        return {}
    # The terminal passes a message in parts as it streams. claudish hides them until the last one, which it shows with the rest.
    # Only the user can read this directory.
    directory = Path(os.environ["XDG_RUNTIME_DIR"]) / "reply-hook"
    directory.mkdir(mode=0o700, exist_ok=True)
    hidden = directory / event["message_id"]
    earlier = hidden.read_text() if hidden.exists() else ""
    whole = earlier + event["delta"]
    output = _show(event, event | {"delta": whole})
    shown = output.get("hookSpecificOutput", {}).get("displayContent")
    if shown == "" and not event["final"]:
        hidden.write_text(whole)
        return output
    hidden.unlink(missing_ok=True)
    if shown is None and earlier:
        return {"hookSpecificOutput": {"hookEventName": "MessageDisplay", "displayContent": whole}}
    return output


def _tool(event: dict) -> dict:
    return _show(event, event)


HANDLERS = {"SessionStart": _start, "UserPromptSubmit": _said, "MessageDisplay": _message, "PreToolUse": _tool}


def main() -> None:
    if not read_by_user():
        return
    # The finally block ends the other hook too.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    event = json.load(sys.stdin)
    if output := HANDLERS[event["hook_event_name"]](event):
        print(json.dumps(output, ensure_ascii=False))


if __name__ == "__main__":
    main()
