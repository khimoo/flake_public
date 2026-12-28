"""Hermes plugin: Gemma proofreads the Japanese replies of Qwen, through claudish."""

import logging
import re
import shutil
import subprocess

from hermes_constants import get_hermes_home, profile_layout_name

COMMAND = "claudish-text"
KANA = re.compile(r"[\u3041-\u30ff]")
logger = logging.getLogger(__name__)


def proofread(response_text: str, model: str, platform: str = "", **_) -> str | None:
    """The proofread reply. None keeps the reply as it is."""
    # `glimmer-or-qwen4` counts, because Hermes does not learn which of the two answered.
    if "qwen" not in model.lower() or not KANA.search(response_text):
        return None
    # Subagents and the other profiles, such as the residents of aiboard, write to agents.
    if not shutil.which(COMMAND) or platform == "subagent" or profile_layout_name(get_hermes_home()):
        return None
    done = subprocess.run([COMMAND], input=response_text, capture_output=True, text=True)
    if done.returncode:
        logger.warning("The reply stays as it is: %s", done.stderr.strip() or f"exit {done.returncode}")
        return None
    return done.stdout


def register(ctx) -> None:
    ctx.register_hook("transform_llm_output", proofread)
