"""Claude Code hook: show what Claude writes to the user in Japanese, translated by PLaMo. reply-hook chooses the events."""

import json
import logging
import sys
import time

from plamo_translate.markdown import needs_translation, protect, split_code
from plamo_translate.queue_client import TranslationError, translation_lease
from plamo_translate.translate import Translator

from claude_tools import TOOLS
from conversation import Conversation, open_fence

# After this, the rest of the text stays in English.
_TIME_LIMIT = 270


def _said(event: dict, deadline: float) -> None:
    # Claude Code also submits prompts of its own, such as <task-notification>.
    if not event["prompt"].lstrip().startswith("<"):
        Conversation(event["session_id"]).add_said(event["prompt"].strip())


def _fence(event: dict) -> str:
    """The code fence open before this part of the message.

    The terminal passes a message in parts as it streams. The Agent SDK, which T3 Code uses, passes it whole."""
    if event["index"] == 0 and event["final"]:
        return ""
    return open_fence(
        event["message_id"],
        lambda fence: None if event["final"] else split_code(event["delta"], fence)[1],
    )


def _has_english(text: str, fence: str = "") -> bool:
    return any(not is_code and needs_translation(protect(run)[0]) for is_code, run in split_code(text, fence)[0])


def _message(event: dict, deadline: float) -> dict | None:
    fence = _fence(event)
    text = event["delta"]
    if not _has_english(text, fence):
        return None
    conversation = Conversation(event["session_id"])
    with translation_lease() as server:
        translator = Translator(server, deadline, said=conversation.said(), pairs=conversation.pairs())
        shown = translator.markdown(text, fence)
    conversation.add_pairs(translator.new_pairs)
    return {"displayContent": shown}


def _tool(event: dict, deadline: float) -> dict | None:
    translate_input = TOOLS[event["tool_name"]]
    texts = []
    translate_input(event["tool_input"], lambda text: texts.append(text) or text)
    if not any(map(_has_english, texts)):
        return None
    conversation = Conversation(event["session_id"])
    with translation_lease() as server:
        translator = Translator(server, deadline, said=conversation.said(), pairs=conversation.pairs())
        translated = translate_input(event["tool_input"], translator.markdown)
    return {"updatedInput": event["tool_input"] | translated}


_HANDLERS = {"UserPromptSubmit": _said, "MessageDisplay": _message, "PreToolUse": _tool}


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="plamo-hook: %(message)s")
    event = json.load(sys.stdin)
    name = event["hook_event_name"]
    try:
        output = _HANDLERS[name](event, time.monotonic() + _TIME_LIMIT)
    except (OSError, TranslationError) as error:
        logging.warning("Showing the English: %s", error)
        return
    if output:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": name, **output}}, ensure_ascii=False))


if __name__ == "__main__":
    main()
