"""Hermes model provider: one request of Hermes is one whole turn of Claude Code.

Claude Code runs its own tools with the user's settings, hooks and login, and keeps the conversation in its own session.
Hermes shows and stores what Claude Code displays, together with the session that continues from there.
"""

import asyncio
from collections.abc import Iterator
import json
import os
from pathlib import Path
import queue
import re
import signal
import subprocess
import tempfile
import threading
from types import SimpleNamespace

from providers import register_provider
from providers.model import ExternalProcess, ModelProvider

NAME = "claude-cli"
# Hermes stores details of this type with the reply, and gives them back only to the provider NAME.
SESSION = f"{NAME}.native_assistant"
EFFORTS = {"low", "medium", "high", "xhigh", "max"}
# Hermes gives up on a stream that is silent for minutes, but a command or the wait for the GPU can take longer.
HEARTBEAT_S = 30
NOTE = """
The text above was written for the tools of Hermes, which you do not have. Use your own tools for the same purpose.
`skill_view(NAME)` means: read `~/.hermes/skills/NAME/SKILL.md` or `~/.hermes/skills/*/NAME/SKILL.md`.
"""


class ClaudeCodeError(RuntimeError):
    def __init__(self, message: str, status_code: int | None = None):
        super().__init__(message)
        # Hermes decides from it whether to try again.
        self.status_code = status_code


def _parts(message: dict) -> list[dict]:
    content = message.get("content") or []
    return [{"type": "text", "text": content}] if isinstance(content, str) else content


def _text(message: dict) -> str:
    return "\n".join(part["text"] for part in _parts(message) if part.get("type") == "text")


def _block(part: dict) -> dict:
    if part.get("type") != "image_url":
        return {"type": "text", "text": part.get("text") or json.dumps(part, ensure_ascii=False)}
    url = part["image_url"]["url"]
    if not (data := re.fullmatch(r"data:([^;,]+);base64,(.+)", url, re.DOTALL)):
        return {"type": "text", "text": url}
    return {"type": "image", "source": {"type": "base64", "media_type": data[1], "data": data[2]}}


def _session(message: dict, cwd: str) -> str | None:
    """The Claude Code session that ends with this reply, if it still exists. Sessions belong to a directory."""
    for detail in message.get("reasoning_details") or []:
        if detail.get("type") == SESSION and detail["cwd"] == cwd:
            projects = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude") / "projects"
            if any(projects.glob(f"*/{detail['session_id']}.jsonl")):
                return detail["session_id"]
    return None


def _prompt(messages: list[dict], cwd: str) -> tuple[str | None, list[dict]]:
    """The session to continue, and what was said since."""
    session, since = None, 0
    for index, message in enumerate(messages, 1):
        if message["role"] == "assistant" and (found := _session(message, cwd)):
            session, since = found, index
    asked = max((index for index, message in enumerate(messages, 1) if message["role"] == "assistant"), default=0)
    blocks = [_block(part) for message in messages[max(since, asked):] for part in _parts(message)]
    # Another model answered in between, or the session is gone.
    missed = [f"{message['role']}: {text}" for message in messages[since:asked]
              if message["role"] != "tool" and (text := _text(message))]
    if missed:
        blocks.insert(0, {"type": "text", "text": "\n\n".join(["Earlier in this conversation:", *missed, "Now:"])})
    return session, blocks


def _chunk(finish_reason: str | None = None, usage: SimpleNamespace | None = None, **delta) -> SimpleNamespace:
    fields = dict.fromkeys(("content", "reasoning_content", "reasoning_details", "tool_calls")) | delta
    choice = SimpleNamespace(index=0, delta=SimpleNamespace(role="assistant", **fields), finish_reason=finish_reason)
    return SimpleNamespace(choices=[choice], model=None, usage=usage)


def _usage(last: dict, output_tokens: int) -> SimpleNamespace:
    cached = last.get("cache_read_input_tokens") or 0
    prompt = (last.get("input_tokens") or 0) + (last.get("cache_creation_input_tokens") or 0) + cached
    return SimpleNamespace(prompt_tokens=prompt, completion_tokens=output_tokens, total_tokens=prompt + output_tokens,
                           prompt_tokens_details=SimpleNamespace(cached_tokens=cached))


class Client:
    # It is a complete client, so Hermes must not wrap it in one for HTTP.
    HERMES_SKIP_TRANSPORT_WRAP = True
    HERMES_SKIP_ASYNC_WRAP = True
    is_closed = False

    def __init__(self, *, command: str | None = None, base_url: str | None = None, api_key: str | None = None, **_):
        self.command, self.base_url, self.api_key = command or "claude", base_url, api_key
        self.chat = SimpleNamespace(completions=SimpleNamespace(create=self.create))
        self._running: set[subprocess.Popen] = set()

    def cancel(self) -> None:
        for process in tuple(self._running):
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)

    close = cancel

    def create(self, *, stream: bool = False, **request):
        if stream:
            return self._chunks(**request)
        try:
            asyncio.get_running_loop()
        except RuntimeError:
            return self._complete(**request)
        return asyncio.to_thread(self._complete, **request)

    def _complete(self, *, model: str, **request) -> SimpleNamespace:
        content, last = "", None
        for last in self._chunks(model=model, **request):
            content += last.choices[0].delta.content or ""
        message = SimpleNamespace(role="assistant", content=content, tool_calls=None, reasoning_content=None,
                                  reasoning_details=last.choices[0].delta.reasoning_details)
        return SimpleNamespace(choices=[SimpleNamespace(index=0, message=message, finish_reason="stop")], model=model,
                               usage=last.usage)

    def _chunks(self, *, model: str, messages: list[dict], tools: list[dict] | None = None, effort: str | None = None,
                **_) -> Iterator[SimpleNamespace]:
        # Hermes withholds its terminal from side tasks such as titles and reviews. Claude Code must not get around that.
        agent = any(tool["function"]["name"] == "terminal" for tool in tools or [])
        # Hermes loads its providers while it loads these modules.
        from agent.runtime_cwd import resolve_agent_cwd
        from terminal_backends.local import served_profile_child_env

        cwd = str(resolve_agent_cwd())
        system = "\n\n".join(_text(message) for message in messages if message["role"] in ("system", "developer"))
        said = [message for message in messages if message["role"] not in ("system", "developer")]
        session, blocks = _prompt(said, cwd if agent else "")
        command = [self.command, "-p", "--model", model, "--verbose",
                   "--input-format", "stream-json", "--output-format", "stream-json"]
        if effort in EFFORTS:
            command += ["--effort", effort]
        if agent:
            # Nobody can answer a permission prompt here.
            command += ["--permission-mode", "auto"]
            if session:
                # A fork, because the user can go back in Hermes and continue from an earlier reply.
                command += ["--resume", session, "--fork-session"]
        else:
            command += ["--tools", "", "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence"]
        with tempfile.NamedTemporaryFile("w") as prompt, tempfile.TemporaryFile("w+") as errors:
            prompt.write(system + NOTE if agent else system)
            prompt.flush()
            command += ["--append-system-prompt-file" if agent else "--system-prompt-file", prompt.name]
            # The `env` that Hermes offers a client lacks what hooks and commands need, such as XDG_RUNTIME_DIR.
            env = served_profile_child_env() | {"CLAUDE_CODE_ENTRYPOINT": "hermes-agent"}
            process = subprocess.Popen(command, cwd=cwd, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                       stderr=errors, text=True, start_new_session=True)
            self._running.add(process)
            try:
                # claudish finds the question of the user only if Claude Code stores it as a string.
                content = ("\n\n".join(block["text"] for block in blocks)
                           if all(block["type"] == "text" for block in blocks) else blocks)
                with process.stdin as stdin:
                    stdin.write(json.dumps({"type": "user", "message": {"role": "user", "content": content}}) + "\n")
                result = yield from self._show(process)
                if process.wait() or not result or result["is_error"]:
                    errors.seek(0)
                    detail = (result or {}).get("result") or errors.read()[-2000:].strip() or f"exit {process.returncode}"
                    raise ClaudeCodeError(f"Claude Code: {detail}", (result or {}).get("api_error_status"))
                details = [{"type": SESSION, "session_id": result["session_id"], "cwd": cwd}] if agent else None
                yield _chunk("stop", _usage(result["last_usage"], result["usage"]["output_tokens"]),
                             reasoning_details=details)
            finally:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGTERM)
                process.wait()
                process.stdout.close()
                self._running.discard(process)

    def _show(self, process: subprocess.Popen) -> Iterator[SimpleNamespace]:
        """Yield what Claude Code displays, and return its last result."""
        lines: queue.SimpleQueue[str | None] = queue.SimpleQueue()

        def read() -> None:
            for line in process.stdout:
                lines.put(line)
            lines.put(None)

        threading.Thread(target=read, daemon=True).start()
        result, last_usage, separator = None, {}, ""
        while True:
            try:
                line = lines.get(timeout=HEARTBEAT_S)
            except queue.Empty:
                yield _chunk()
                continue
            if line is None:
                return result and result | {"last_usage": last_usage}
            event = json.loads(line)
            if event["type"] == "result":
                result = event
            # The messages of a subagent are for Claude.
            if event["type"] != "assistant" or event.get("parent_tool_use_id") or event.get("error"):
                yield _chunk()
                continue
            last_usage = event["message"]["usage"]
            for block in event["message"]["content"]:
                if block["type"] == "text" and block["text"]:
                    yield _chunk(content=separator + block["text"])
                    separator = "\n\n"
                elif block["type"] == "tool_use":
                    call = json.dumps(block["input"], ensure_ascii=False)
                    yield _chunk(reasoning_content=f"{block['name']} {call[:300]}\n")


profile = ModelProvider(
    name=NAME,
    display_name="Claude Code",
    # Claude Code resolves these to its latest models.
    models=("opus", "sonnet", "haiku", "fable"),
    transport=ExternalProcess(command="claude", login_args=("auth", "login"), client=Client),
    supports_streaming=True,
    request_options=lambda request: {"effort": request.effort},
).profile()
# Hermes never streams from the `acp://` address that it gives every external process, whatever `supports_streaming` says.
profile.base_url = f"process://{NAME}"
profile.native_reasoning_details_type = SESSION
profile.default_aux_model = "haiku"
# Claude Code compacts its own session. A smaller value makes Hermes compact a history that Claude Code does not read.
profile.get_model_context_length = lambda model: 1_000_000
register_provider(profile)
