"""Claude Code hook: have Claude write in English, and show it to the user in Japanese."""

from collections.abc import Callable
import json
import logging
import sys
import time

from .markdown import needs_translation, protect, split_code
from .queue_client import TranslationError, translation_lease
from .session import Conversation, open_fence, read_by_user
from .translate import Translator

# Below the hook timeout in the README: Claude Code drops the whole translation when the hook times out.
_TIME_LIMIT = 270

_SEND_TO_USER = "mcp__t3-code__send_to_user"

_INSTRUCTIONS = f"""\
A hook translates what you write to the user from English into Japanese before the user sees it. You and the transcript keep your English replies.

- Write every reply, every progress note, and the input of AskUserQuestion and {_SEND_TO_USER} in English, even though the user writes in Japanese. Do not translate them yourself.
- Write complete sentences. Put code, commands, paths and identifiers in backticks or fenced blocks, which the hook leaves as they are.
- The answer to AskUserQuestion comes back in Japanese.
- The hook translates nothing else. Write files, commit messages and text for other tools in the language they would otherwise have. Quote or draft Japanese text as Japanese.
- If the user asks you to stop translating, reply in Japanese for the rest of the session. The hook shows Japanese as it is.
"""


def _instruct(event: dict, deadline: float) -> dict:
    return {"additionalContext": _INSTRUCTIONS}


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
    # A subagent writes to Claude, not to the user.
    if "agent_id" in event:
        return None
    fence = _fence(event)
    text = event["delta"]
    if not _has_english(text, fence):
        return None
    conversation = Conversation(event["session_id"])
    with translation_lease() as server:
        translator = Translator(server, deadline, conversation.said(), conversation.pairs())
        shown = translator.markdown(text, fence)
    conversation.add_pairs(translator.new_pairs)
    return {"displayContent": shown}


def _questions(tool_input: dict, translate: Callable[[str], str]) -> dict:
    def options(originals: list[dict]) -> list[dict]:
        translated = [
            option | {key: translate(option[key]) for key in ("label", "description") if key in option}
            for option in originals
        ]
        # The answer that Claude receives is the label.
        if len({option["label"] for option in translated}) < len(originals):
            return [new | {"label": old["label"]} for new, old in zip(translated, originals)]
        return translated

    return {
        "questions": [
            question
            | {key: translate(question[key]) for key in ("question", "header") if key in question}
            | {"options": options(question["options"])}
            for question in tool_input["questions"]
        ]
    }


_TOOLS = {
    "AskUserQuestion": _questions,
    _SEND_TO_USER: lambda tool_input, translate: {"message": translate(tool_input["message"])},
}


def _tool(event: dict, deadline: float) -> dict | None:
    translate_input = _TOOLS[event["tool_name"]]
    texts = []
    translate_input(event["tool_input"], lambda text: texts.append(text) or text)
    if not any(map(_has_english, texts)):
        return None
    conversation = Conversation(event["session_id"])
    with translation_lease() as server:
        translator = Translator(server, deadline, conversation.said(), conversation.pairs())
        translated = translate_input(event["tool_input"], translator.markdown)
    return {"updatedInput": event["tool_input"] | translated}


_HANDLERS = {"SessionStart": _instruct, "UserPromptSubmit": _said, "MessageDisplay": _message, "PreToolUse": _tool}


def main() -> None:
    if not read_by_user():
        return
    logging.basicConfig(level=logging.INFO, format="plamo-translate: %(message)s")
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
