"""Hermes plugin: hand the replies of Qwen to the hook that rewrites those of Claude Code."""

from contextvars import ContextVar
from dataclasses import dataclass
import functools
import json
import os
import shutil
import subprocess
import tempfile
import uuid

from hermes_constants import get_hermes_home, profile_layout_name
from tools.context import is_interrupted
from tools.skill_provenance import is_background_review

HOOK = "claudish-hook"
HEARTBEAT_SECONDS = 5.0
STOP_SECONDS = 5.0
questions: dict[str, str] = {}


@dataclass
class ActiveTransform:
    agent: object | None
    active: bool = True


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
        output = run_hook(json.dumps(event))
    return json.loads(output)["hookSpecificOutput"]["displayContent"] if output else None


def interactive_session_env() -> dict[str, str]:
    return os.environ | {"CLAUDE_CODE_ENTRYPOINT": "hermes-agent", "CLAUDE_PID": str(os.getpid())}


def run_hook(payload: str) -> str | None:
    with subprocess.Popen([HOOK], env=interactive_session_env(), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True) as hook:
        try:
            while True:
                try:
                    return hook.communicate(payload, timeout=HEARTBEAT_SECONDS)[0]
                except subprocess.TimeoutExpired:
                    payload = None
                transform = current_transform()
                if is_interrupted() or (transform is not None and not transform.active):
                    return None
                touch = getattr(transform and transform.agent, "_touch_activity", None)
                if callable(touch):
                    touch("rewriting reply")
        finally:
            if hook.poll() is None:
                stop(hook)


def stop(hook: subprocess.Popen) -> None:
    # Killed at once, the hook would leave the request that waits for the GPU in the queue.
    hook.terminate()
    try:
        hook.wait(timeout=STOP_SECONDS)
    except subprocess.TimeoutExpired:
        hook.kill()
        hook.wait()


def current_transform() -> ActiveTransform | None:
    from agent import turn_finalizer

    transforming = getattr(turn_finalizer, "_claudish_transform", None)
    return None if transforming is None else transforming.get()


def expose_agent_to_transforms() -> None:
    """Hermes passes no agent to transform_llm_output, and only the agent can report activity to the watchdog."""
    from agent import turn_finalizer

    # Every profile of a Gateway loads its own copy of this module, so the variable lives in the one they share.
    transforming = ContextVar("claudish_transform", default=None)
    if vars(turn_finalizer).setdefault("_claudish_transform", transforming) is not transforming:
        return
    apply = turn_finalizer.apply_llm_output_transform

    @functools.wraps(apply)
    def apply_with_agent(agent, *args, **kwargs):
        transform = ActiveTransform(agent)
        token = transforming.set(transform)
        try:
            return apply(agent, *args, **kwargs)
        finally:
            transform.active = False
            transform.agent = None
            transforming.reset(token)

    turn_finalizer.apply_llm_output_transform = apply_with_agent


def register(ctx) -> None:
    expose_agent_to_transforms()
    ctx.register_hook("pre_llm_call", remember)
    ctx.register_hook("transform_llm_output", rewrite)
