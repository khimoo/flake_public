"""Hermes model provider: one request of Hermes is one whole turn of Claude Code.

Claude Code runs its own tools with the user's settings, hooks and login, and keeps the conversation in its own session.
Hermes shows and stores what Claude Code displays, together with the place in the session that continues from there.
Claude Code stays open for a while after its answer, so that the next request does not have to load the session again.
"""

import asyncio
from collections.abc import Iterator
import json
import math
import os
from pathlib import Path
import queue
import re
import shutil
import signal
import subprocess
import tempfile
import threading
import time
from types import SimpleNamespace

from providers import register_provider
from providers.model import ExternalProcess, ModelProvider

NAME = "claude-cli"
# Hermes stores details of this type with the reply, and gives them back only to the provider NAME.
SESSION = f"{NAME}.native_assistant"
BROWSER = "hermes-browser-mcp"
EFFORTS = {"low", "medium", "high", "xhigh", "max"}
# Hermes gives up on a stream that is silent for minutes, but a command or the wait for the GPU can take longer.
HEARTBEAT_S = 30
IDLE_S = 600
# `claude -p` gives subagents in the background this long, and lets a command run until its own time limit.
BACKGROUND_S = 600
# Claude Code starts to answer the end of a background task in less than a second.
FOLLOW_UP_S = 10
NOTE = """
The text above was written for the tools of Hermes, which you do not have. Use your own tools for the same purpose.
`skill_view(NAME)` means: read `NAME/SKILL.md` or `*/NAME/SKILL.md` in the first of these directories that has it: %s.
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


def _place(message: dict, cwd: str) -> tuple[str, str | None] | None:
    """The session and its message that this reply ends with, if they still exist. Sessions belong to a directory."""
    for detail in message.get("reasoning_details") or []:
        if detail.get("type") == SESSION and detail["cwd"] == cwd:
            session, last = detail["session_id"], detail.get("message")
            projects = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude") / "projects"
            for path in projects.glob(f"*/{session}.jsonl"):
                if not last or last in path.read_text():
                    return session, last
    return None


def _prompt(messages: list[dict], cwd: str) -> tuple[tuple[str, str | None] | None, list[dict]]:
    """The place to continue from, and what was said since."""
    replies = [index for index, message in enumerate(messages, 1) if message["role"] == "assistant"]
    asked = replies[-1] if replies else 0
    place, since = next(((found, index) for index in reversed(replies) if (found := _place(messages[index - 1], cwd))),
                        (None, 0))
    blocks = [_block(part) for message in messages[asked:] for part in _parts(message)]
    # Another model answered in between, or the session is gone.
    missed = [f"{message['role']}: {text}" for message in messages[since:asked]
              if message["role"] != "tool" and (text := _text(message))]
    if missed:
        blocks.insert(0, {"type": "text", "text": "\n\n".join(["Earlier in this conversation:", *missed, "Now:"])})
    return place, blocks


def _chunk(finish_reason: str | None = None, usage: SimpleNamespace | None = None, **delta) -> SimpleNamespace:
    fields = dict.fromkeys(("content", "reasoning_content", "reasoning_details", "tool_calls")) | delta
    choice = SimpleNamespace(index=0, delta=SimpleNamespace(role="assistant", **fields), finish_reason=finish_reason)
    return SimpleNamespace(choices=[choice], model=None, usage=usage)


def _usage(last: dict, output_tokens: int) -> SimpleNamespace:
    cached = last.get("cache_read_input_tokens") or 0
    prompt = (last.get("input_tokens") or 0) + (last.get("cache_creation_input_tokens") or 0) + cached
    return SimpleNamespace(prompt_tokens=prompt, completion_tokens=output_tokens, total_tokens=prompt + output_tokens,
                           prompt_tokens_details=SimpleNamespace(cached_tokens=cached))


def _patience(tasks: list[dict]) -> float:
    if any(task["task_type"] == "local_bash" for task in tasks):
        return math.inf
    return BACKGROUND_S if tasks else FOLLOW_UP_S


class Process:
    """One running Claude Code."""

    def __init__(self, command: list[str], system: tuple[str, str], cwd: str):
        option, text = system
        self._errors = tempfile.TemporaryFile("w+")
        self._system = tempfile.NamedTemporaryFile("w")
        self._system.write(text)
        self._system.flush()
        # Hermes loads its providers while it loads this module.
        from terminal_backends.local import served_profile_child_env

        # The `env` that Hermes offers a client lacks what hooks and commands need, such as XDG_RUNTIME_DIR.
        env = served_profile_child_env() | {"CLAUDE_CODE_ENTRYPOINT": "hermes-agent"}
        self._process = subprocess.Popen([*command, option, self._system.name], cwd=cwd, env=env,
                                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self._errors, text=True,
                                         start_new_session=True)
        self._lines: queue.SimpleQueue[str | None] = queue.SimpleQueue()
        self.idle = self._stopped = False
        threading.Thread(target=self._read, daemon=True).start()

    @property
    def alive(self) -> bool:
        return not self._stopped and self._process.poll() is None

    def stop(self) -> None:
        if self.alive:
            self._stopped = True
            os.killpg(self._process.pid, signal.SIGTERM)

    def _read(self) -> None:
        with self._process.stdout as lines:
            for line in lines:
                self._lines.put(line)
                # A timer of Claude Code started a turn that nobody would see.
                if self.idle and json.loads(line).get("subtype") == "init":
                    self.stop()
        self._process.wait()
        self._lines.put(None)

    def _error(self, result: dict) -> ClaudeCodeError:
        self._errors.seek(0)
        detail = (result.get("result") or "\n".join(result.get("errors") or [])
                  or self._errors.read()[-2000:].strip() or f"exit {self._process.poll()}")
        return ClaudeCodeError(f"Claude Code: {detail}", result.get("api_error_status"))

    def answer(self, blocks: list[dict]) -> Iterator[SimpleNamespace]:
        """Yield what Claude Code displays, and return its usage and the place where the answer ends."""
        # claudish finds the question of the user only if Claude Code stores it as a string.
        content = ("\n\n".join(block["text"] for block in blocks)
                   if all(block["type"] == "text" for block in blocks) else blocks)
        self._process.stdin.write(json.dumps({"type": "user", "message": {"role": "user", "content": content}}) + "\n")
        self._process.stdin.flush()
        last, usage, output_tokens, texts, separator = None, {}, 0, [], ""
        # Claude Code answers again when its background tasks end.
        result, answered, tasks, unread, waiting, deadline = None, False, [], False, False, math.inf
        while (left := deadline - time.monotonic()) > 0:
            try:
                line = self._lines.get(timeout=min(HEARTBEAT_S, left))
            except queue.Empty:
                yield _chunk()
                continue
            if line is None:
                raise self._error({})
            event = json.loads(line)
            match event["type"], event.get("subtype"):
                case "system", "init":
                    waiting, unread, deadline = False, False, math.inf
                case "system", "background_tasks_changed":
                    tasks = event["tasks"]
                    if waiting:
                        deadline = time.monotonic() + _patience(tasks)
                case "system", "task_notification":
                    unread = True
                case "user", _:
                    # Claude reads the news together with the results of its tools.
                    unread = False
                case "result", _:
                    if texts:
                        yield _chunk(content=separator + "\n\n".join(texts))
                        texts, separator = [], "\n\n"
                    result = event
                    if result["is_error"]:
                        raise self._error(result)
                    output_tokens += result["usage"]["output_tokens"]
                    # A resumed session first reports the background tasks that ended with its old process.
                    answered = answered or (result.get("origin") or {}).get("kind") != "task-notification"
                    if answered and not tasks and not unread:
                        break
                    waiting, deadline = True, time.monotonic() + _patience(tasks)
            # The messages of a subagent are for Claude.
            if event["type"] != "assistant" or event.get("parent_tool_use_id") or event.get("error"):
                yield _chunk()
                continue
            last, usage = event["uuid"], event["message"]["usage"]
            for block in event["message"]["content"]:
                if block["type"] == "text" and block["text"]:
                    texts.append(block["text"])
                elif block["type"] == "tool_use":
                    # Hermes would join a note about the work with the answer, so it goes where the tools are.
                    if texts:
                        yield _chunk(reasoning_content="\n\n".join(texts) + "\n")
                        texts = []
                    call = json.dumps(block["input"], ensure_ascii=False)
                    yield _chunk(reasoning_content=f"{block['name']} {call[:300]}\n")
        if tasks:
            self.stop()
        return _usage(usage, output_tokens), (result["session_id"], last)


class Idle:
    """The processes that wait for the next request, by the place where their session ends."""

    def __init__(self):
        self._lock = threading.Lock()
        self._processes: dict[tuple[str, str | None], tuple[Process, tuple, threading.Timer]] = {}

    def put(self, place: tuple[str, str | None], process: Process, launch: tuple) -> None:
        timer = threading.Timer(IDLE_S, self._expire, (place,))
        timer.daemon = True
        with self._lock:
            process.idle = True
            self._processes[place] = process, launch, timer
        timer.start()

    def take(self, place: tuple[str, str | None], launch: tuple) -> Process | None:
        with self._lock:
            process, launched, timer = self._processes.pop(place, (None, None, None))
            if not process:
                return None
            process.idle = False
        timer.cancel()
        if launched == launch and process.alive:
            return process
        process.stop()
        return None

    def _expire(self, place: tuple[str, str | None]) -> None:
        with self._lock:
            process, _, _ = self._processes.pop(place, (None, None, None))
        if process:
            process.stop()


# Hermes makes a new client for many requests.
IDLE = Idle()


class Client:
    # It is a complete client, so Hermes must not wrap it in one for HTTP.
    HERMES_SKIP_TRANSPORT_WRAP = True
    HERMES_SKIP_ASYNC_WRAP = True
    is_closed = False

    def __init__(self, *, command: str | None = None, base_url: str | None = None, api_key: str | None = None, **_):
        self.command, self.base_url, self.api_key = command or "claude", base_url, api_key
        self.chat = SimpleNamespace(completions=SimpleNamespace(create=self.create))
        self._running: set[Process] = set()

    def cancel(self) -> None:
        for process in tuple(self._running):
            process.stop()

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
        # Hermes loads its providers while it loads this module.
        from agent.runtime_cwd import resolve_agent_cwd
        from agent.skill_utils import get_external_skills_dirs
        from hermes_constants import get_hermes_home, get_skills_dir, profile_layout_name

        cwd = str(resolve_agent_cwd())
        system = "\n\n".join(_text(message) for message in messages if message["role"] in ("system", "developer"))
        said = [message for message in messages if message["role"] not in ("system", "developer")]
        place, blocks = _prompt(said, cwd if agent else "")
        command = [self.command, "-p", "--model", model, "--verbose",
                   "--input-format", "stream-json", "--output-format", "stream-json"]
        if effort in EFFORTS:
            command += ["--effort", effort]
        if agent:
            # Nobody can answer a permission prompt here.
            command += ["--permission-mode", "auto"]
            # The browser is logged in as the user, so the other profiles, such as the residents of aiboard, do not get it.
            if shutil.which(BROWSER) and not profile_layout_name(get_hermes_home()):
                command += ["--mcp-config", json.dumps({"mcpServers": {"browser": {"command": BROWSER}}})]
        else:
            command += ["--tools", "", "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence"]
        note = NOTE % ", ".join(f"`{path}`" for path in (get_skills_dir(), *get_external_skills_dirs()))
        prompt = ("--append-system-prompt-file", system + note) if agent else ("--system-prompt-file", system)
        launch = (command, prompt, cwd)
        process = place and IDLE.take(place, launch)
        if not process:
            if place:
                # A fork, because the user can go back in Hermes and continue from an earlier reply.
                session, last = place
                command = [*command, "--resume", session, "--fork-session"]
                command += ["--resume-session-at", last] if last else []
            process = Process(command, prompt, cwd)
        self._running.add(process)
        kept = False
        try:
            usage, end = yield from process.answer(blocks)
            details = None
            if agent:
                session, last = end
                details = [{"type": SESSION, "session_id": session, "message": last, "cwd": cwd}]
                self._running.discard(process)
                IDLE.put(end, process, launch)
                kept = True
            yield _chunk("stop", usage, reasoning_details=details)
        finally:
            self._running.discard(process)
            if not kept:
                process.stop()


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
