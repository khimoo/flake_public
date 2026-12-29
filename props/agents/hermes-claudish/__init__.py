"""Hermes plugin: hand the replies of Qwen to the hook that rewrites those of Claude Code."""

import json
import os
import shutil
import subprocess
import tempfile
import uuid

from hermes_constants import get_hermes_home, profile_layout_name
from tools.skill_provenance import is_background_review

HOOK = "claudish-hook"
questions: dict[str, str] = {}


def remember(session_id: str, user_message, **_) -> None:
    if isinstance(user_message, str) and not is_background_review():
        questions[session_id] = user_message


def rewrite(response_text: str, session_id: str, model: str, platform: str = "", **_) -> str | None:
    """The rewritten reply. None keeps the reply as it is."""
    # A program or an agent reads these. The other profiles are such agents too, like the residents of aiboard.
    if is_background_review() or platform == "subagent" or profile_layout_name(get_hermes_home()):
        return None
    question = questions.pop(session_id, "")
    # `glimmer-or-qwen4` counts, because Hermes does not learn which of the two answered.
    if "qwen" not in model.lower() or not shutil.which(HOOK):
        return None
    with tempfile.NamedTemporaryFile("w") as transcript:
        transcript.write(json.dumps({"type": "user", "message": {"role": "user", "content": question}}) + "\n")
        transcript.flush()
        event = {"hook_event_name": "MessageDisplay", "session_id": session_id, "message_id": uuid.uuid4().hex,
                 "index": 0, "final": True, "delta": response_text, "transcript_path": transcript.name}
        # The hook looks here whether a person reads the session.
        env = os.environ | {"CLAUDE_CODE_ENTRYPOINT": "hermes-agent", "CLAUDE_PID": str(os.getpid())}
        # The hook gives up by itself, before Hermes stops the silent turn (rewriter.nix).
        output = subprocess.run([HOOK], env=env, input=json.dumps(event), stdout=subprocess.PIPE, text=True).stdout
    return json.loads(output)["hookSpecificOutput"]["displayContent"] if output else None


def register(ctx) -> None:
    ctx.register_hook("pre_llm_call", remember)
    ctx.register_hook("transform_llm_output", rewrite)
