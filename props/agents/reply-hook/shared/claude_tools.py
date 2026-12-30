"""The tools whose input the user reads, and how to translate each text in that input."""

from collections.abc import Callable

SEND_TO_USER = "mcp__t3-code__send_to_user"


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


TOOLS = {
    "AskUserQuestion": _questions,
    SEND_TO_USER: lambda tool_input, translate: {"message": translate(tool_input["message"])},
}
