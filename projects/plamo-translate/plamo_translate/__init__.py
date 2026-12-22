"""Hermes plugin: translate English replies from Claude/OpenAI models into natural Japanese
via local PLaMo 3 Translate (llama.cpp).

- Targets Claude / OpenAI (GPT / Codex) models only; Gemini and other models pass through untouched.
- Injects a compact English-output instruction into new sessions for target models.
- Restores prior translated assistant replies back to their English originals via ``llm_request``
  middleware (supporting both Chat Completions/Anthropic ``messages`` and Responses API ``input``)
  so multi-turn conversations do not drift back into Japanese.
- Translates ``clarify`` tool questions and choices via ``tool_request`` middleware.
- Skips internal ``background_review`` turns so memory/skill review never invokes PLaMo.
- Passes the user's chat messages in ``chat_template_kwargs.context`` and fills ``messages`` with
  as many recent (English, Japanese) translation pairs as fit within the server's context budget.
- Uses hold_stream=False (streams English immediately, then replaces the final reply with Japanese).
- Waits for a GPU queue lease before contacting the local translation server.
"""

from __future__ import annotations

import math
import logging
import re
import threading
from collections import deque
from pathlib import Path
from typing import Any, Mapping

import yaml

from .history_store import lookup_english, store_mapping
from .markdown_protect import (
    looks_already_japanese,
    protect_markdown,
    restore_markdown,
    split_chunks,
)
from .queue_client import HttpStatusError, Server, TranslationError, request_json, translation_lease

logger = logging.getLogger("plamo_translate")

_PLUGIN_DIR = Path(__file__).resolve().parent
_CONFIG_PATH = _PLUGIN_DIR / "config.yaml"
_TRANSLATION_NOTICE = "PLaMo で翻訳できなかったため、原文を表示します。"
_TARGET_MODEL_PATTERNS = ("claude", "anthropic", "gpt-", "openai", "codex")
_EXCLUDED_MODEL_PATTERNS = ("gemini", "google/")
_REASONING_MODEL = re.compile(r"(?:^|/)o[134](?:$|[-:])")

_SYSTEM_PROMPT_TEXT = (
    "Write your user-facing replies in clear, well-structured English "
    "(use concise headings and bullet points where helpful; keep code blocks, "
    "commands, file paths, URLs, and identifiers verbatim). "
    "A downstream translator automatically converts your reply into natural Japanese for the user, "
    "so do not translate the reply into Japanese yourself or apologize for writing in English "
    "unless the user explicitly asks you to draft, quote, or edit Japanese text directly."
)

# Openings of Hermes background memory/skill review turns (agent/background_review.py)
_BACKGROUND_REVIEW_PREFIXES = (
    "Review the conversation above and update the skill library",
    "Review the conversation above and consider saving to memory",
    "Review the conversation above and update two things:",
)

# Per-session in-memory state (bounded to avoid unbounded growth in long-lived gateway)
_STATE_LOCK = threading.Lock()
_MAX_SESSIONS = 64
_MAX_PAIRS_PER_SESSION = 32
_MAX_USER_MSGS_PER_SESSION = 64
_MAX_SKIP_TURNS = 256
_SESSION_USER_MSGS: dict[str, list[str]] = {}
_SESSION_PAIRS: dict[str, deque[tuple[str, str]]] = {}
_SESSION_MODELS: dict[str, tuple[str, str]] = {}
_SESSION_ORDER: deque[str] = deque()
_SKIP_TURN_IDS: deque[str] = deque(maxlen=_MAX_SKIP_TURNS)

_FENCED_CODE_COMPACT_RE = re.compile(r"(```|~~~)[^\n]*\n[\s\S]*?\n\1")


def load_config(path: Path = _CONFIG_PATH) -> dict[str, Any]:
    defaults: dict[str, Any] = {
        "form": None,
        "glossary": [],
        "ctx_size": 2048,
        "request_timeout_seconds": 90,
        "cpu_request_timeout_seconds": 300,
        "startup_timeout_seconds": 30,
        "gpu_wait_seconds": 5,
        "max_chunk_chars": 1800,
    }
    if not path.is_file():
        return defaults
    try:
        loaded = yaml.safe_load(path.read_text(encoding="utf-8"))
    except (OSError, ValueError, yaml.YAMLError):
        logger.warning("Could not read optional PLaMo translation settings")
        return defaults
    if not isinstance(loaded, dict):
        return defaults
    for key, default in defaults.items():
        if key not in loaded:
            continue
        value = loaded[key]
        if key.endswith("_seconds"):
            try:
                value = float(value)
            except (TypeError, ValueError, OverflowError):
                value = 0
            if not math.isfinite(value) or value <= 0:
                logger.warning("Ignoring invalid PLaMo %s", key)
                value = default
        defaults[key] = value
    return defaults


def is_target_model(model: str = "", provider: str = "") -> bool:
    model = (model or "").lower()
    label = f"{provider or ''} {model}".lower()
    return not any(pattern in label for pattern in _EXCLUDED_MODEL_PATTERNS) and (
        any(pattern in label for pattern in _TARGET_MODEL_PATTERNS)
        or _REASONING_MODEL.search(model) is not None
    )


def is_background_review_message(text: str) -> bool:
    if not text:
        return False
    return text.lstrip().startswith(_BACKGROUND_REVIEW_PREFIXES)


def _mark_skip_turn(turn_id: str) -> None:
    if not turn_id:
        return
    with _STATE_LOCK:
        if turn_id not in _SKIP_TURN_IDS:
            _SKIP_TURN_IDS.append(turn_id)


def _is_skipped_turn(turn_id: str) -> bool:
    if not turn_id:
        return False
    with _STATE_LOCK:
        return turn_id in _SKIP_TURN_IDS


def _sanitize_plamo_text(text: str) -> str:
    """Prevent PLaMo special tag injection (causes HTTP 400)."""
    return text.replace("<|plamo:", "<| plamo:")


def estimate_tokens(text: str) -> int:
    """Conservative token count estimate for PLaMo 3 (EN ~3.5 chars/tok, JA ~2.0 chars/tok)."""
    if not text:
        return 0
    ascii_chars = sum(1 for ch in text if ord(ch) < 128)
    non_ascii = len(text) - ascii_chars
    return int(ascii_chars / 3.0 + non_ascii / 1.4) + 12


def _extract_user_text(content: Any) -> str:
    if isinstance(content, str):
        return content.strip()
    if isinstance(content, list):
        parts: list[str] = []
        for item in content:
            if isinstance(item, dict) and item.get("type") == "text":
                t = item.get("text")
                if isinstance(t, str) and t.strip():
                    parts.append(t.strip())
        return "\n".join(parts)
    return ""


def _is_internal_user_message(text: str) -> bool:
    if not text:
        return True
    if is_background_review_message(text):
        return True
    markers = (
        "[INTERNAL NOTIFICATION",
        "[IMPORTANT: Background process",
    )
    return any(text.startswith(m) for m in markers)


def _touch_session(session_id: str) -> None:
    if session_id in _SESSION_ORDER:
        _SESSION_ORDER.remove(session_id)
    _SESSION_ORDER.append(session_id)
    while len(_SESSION_ORDER) > _MAX_SESSIONS:
        old = _SESSION_ORDER.popleft()
        _SESSION_USER_MSGS.pop(old, None)
        _SESSION_PAIRS.pop(old, None)
        _SESSION_MODELS.pop(old, None)


def record_session_model(session_id: str, model: str, provider: str = "") -> None:
    if not session_id or not model:
        return
    with _STATE_LOCK:
        _touch_session(session_id)
        _SESSION_MODELS[session_id] = (model, provider)


def get_session_model(session_id: str) -> tuple[str, str]:
    with _STATE_LOCK:
        return _SESSION_MODELS.get(session_id, ("", ""))


def record_user_messages(
    session_id: str,
    user_message: str = "",
    conversation_history: Any = None,
) -> None:
    if not session_id:
        return
    collected: list[str] = []
    if isinstance(conversation_history, list):
        for msg in conversation_history:
            if not isinstance(msg, dict) or msg.get("role") != "user":
                continue
            txt = _extract_user_text(msg.get("content"))
            if txt and not _is_internal_user_message(txt):
                collected.append(txt)
    cur = (user_message or "").strip()
    if cur and not _is_internal_user_message(cur):
        if not collected or collected[-1] != cur:
            collected.append(cur)
    if not collected:
        return
    with _STATE_LOCK:
        _touch_session(session_id)
        _SESSION_USER_MSGS[session_id] = collected[-_MAX_USER_MSGS_PER_SESSION:]


def record_translation_pair(session_id: str, source_en: str, translated_ja: str) -> None:
    if not session_id:
        return
    src = _FENCED_CODE_COMPACT_RE.sub("[code block]", source_en).strip()
    dst = _FENCED_CODE_COMPACT_RE.sub("[code block]", translated_ja).strip()
    if not src or not dst:
        return
    with _STATE_LOCK:
        _touch_session(session_id)
        buf = _SESSION_PAIRS.setdefault(session_id, deque(maxlen=_MAX_PAIRS_PER_SESSION))
        buf.append((src, dst))


def get_session_context_and_pairs(session_id: str) -> tuple[list[str], list[tuple[str, str]]]:
    if not session_id:
        return [], []
    with _STATE_LOCK:
        user_msgs = list(_SESSION_USER_MSGS.get(session_id, ()))
        pairs = list(_SESSION_PAIRS.get(session_id, ()))
    return user_msgs, pairs


def build_translation_request(
    chunk: str,
    user_messages: list[str],
    history_pairs: list[tuple[str, str]],
    cfg: Mapping[str, Any],
) -> tuple[list[dict[str, str]], str, int]:
    """Pack user chat messages into ``context`` and as many recent (en, ja) pairs as fit
    into ``messages`` without exceeding ``ctx_size``.

    Returns ``(messages, context_str, max_tokens)``.
    """
    ctx_size = int(cfg.get("ctx_size", 2048))
    chunk_clean = _sanitize_plamo_text(chunk)
    chunk_tok = estimate_tokens(chunk_clean)

    output_reserve = min(max(256, int(chunk_tok * 1.5) + 128), max(256, ctx_size - chunk_tok - 120))
    overhead = 96
    remaining = max(0, ctx_size - chunk_tok - output_reserve - overhead)

    context_str = ""
    if user_messages and remaining > 32:
        header = "ユーザーとの会話履歴（ユーザー側の発言）:\n"
        context_cap = int(remaining * 0.70) if history_pairs else remaining
        chosen_u: list[str] = []
        used = estimate_tokens(header)
        for msg in reversed(user_messages):
            clean = _sanitize_plamo_text(msg)
            line = f"- {clean}"
            cost = estimate_tokens(line)
            if used + cost <= context_cap:
                chosen_u.append(line)
                used += cost
            elif not chosen_u and context_cap > 48:
                max_chars = max(60, int((context_cap - used) * 1.4))
                chosen_u.append(f"- {clean[:max_chars]}")
                used = context_cap
                break
            else:
                break
        if chosen_u:
            chosen_u.reverse()
            context_str = header + "\n".join(chosen_u)
            remaining = max(0, remaining - used)

    chosen_pairs: list[tuple[str, str]] = []
    for src, dst in reversed(history_pairs):
        s_clean = _sanitize_plamo_text(src)
        d_clean = _sanitize_plamo_text(dst)
        if not s_clean or not d_clean:
            continue
        pair_cost = estimate_tokens(s_clean) + estimate_tokens(d_clean) + 12
        if pair_cost <= remaining:
            chosen_pairs.append((s_clean, d_clean))
            remaining -= pair_cost
        else:
            break
    chosen_pairs.reverse()

    messages: list[dict[str, str]] = []
    for s_clean, d_clean in chosen_pairs:
        messages.append({"role": "user", "content": s_clean})
        messages.append({"role": "assistant", "content": d_clean})
    messages.append({"role": "user", "content": chunk_clean})

    return messages, context_str, output_reserve


def _post_chat_completions(
    messages: list[dict[str, str]],
    context_str: str,
    max_tokens: int,
    cfg: Mapping[str, Any],
    server: Server,
) -> str:
    kwargs: dict[str, Any] = {"source_lang": "en", "target_lang": "ja"}
    form = cfg.get("form")
    if form in ("polite", "plain"):
        kwargs["form"] = form
    if context_str:
        kwargs["context"] = context_str
    glossary = cfg.get("glossary")
    if isinstance(glossary, list) and glossary:
        kwargs["glossary"] = glossary

    payload = {
        "model": "plamo-3-translate",
        "messages": messages,
        "chat_template_kwargs": kwargs,
        "temperature": 0,
        "max_tokens": max_tokens,
        "stop": ["<|plamo:tag|>", "<|plamo:bos|>"],
    }
    body = request_json(
        server.port, "POST", "/v1/chat/completions", server.request_timeout, payload
    )
    try:
        translation = body["choices"][0]["message"]["content"]
    except (KeyError, IndexError, TypeError):
        raise TranslationError("PLaMo returned an invalid completion") from None
    if not isinstance(translation, str) or not translation.strip():
        raise TranslationError("PLaMo returned an empty completion")
    return translation


def _translate_chunk(
    chunk: str,
    cfg: Mapping[str, Any],
    server: Server,
    *,
    user_messages: list[str] | None = None,
    history_pairs: list[tuple[str, str]] | None = None,
) -> str:
    u_msgs = user_messages or []
    pairs = history_pairs or []
    messages, context_str, max_tokens = build_translation_request(chunk, u_msgs, pairs, cfg)
    try:
        return _post_chat_completions(messages, context_str, max_tokens, cfg, server)
    except HttpStatusError as exc:
        if exc.status == 400 and (len(messages) > 1 or context_str):
            logger.warning("PLaMo HTTP 400 (likely context limit); retrying with trimmed history")
            trim_u = u_msgs[-1:] if u_msgs else []
            messages2, context2, max_tokens2 = build_translation_request(chunk, trim_u, [], cfg)
            return _post_chat_completions(messages2, context2, max_tokens2, cfg, server)
        raise


def _translate_short_text(
    text: str,
    cfg: Mapping[str, Any],
    server: Server,
    *,
    user_messages: list[str] | None = None,
    history_pairs: list[tuple[str, str]] | None = None,
) -> str:
    """Translate a short UI string within the active lease."""
    if not text or not text.strip():
        return text
    protected = protect_markdown(text)
    if looks_already_japanese(protected.masked):
        return text
    ja = _translate_chunk(
        protected.masked,
        cfg,
        server,
        user_messages=user_messages,
        history_pairs=history_pairs,
    ).strip()
    restored, missing = restore_markdown(ja, protected.tokens)
    if missing:
        raise TranslationError("PLaMo omitted protected Markdown from the question")
    return restored


def translate_reply(
    response_text: str,
    cfg: Mapping[str, Any],
    *,
    session_id: str = "",
) -> str | None:
    """Translate an English Markdown reply. Return None when no translation is needed."""
    if not response_text or not response_text.strip():
        return None
    protected = protect_markdown(response_text)
    if looks_already_japanese(protected.masked):
        return None

    user_msgs, pairs = get_session_context_and_pairs(session_id)
    running_pairs = list(pairs)

    max_chars = int(cfg.get("max_chunk_chars", 1800))
    chunks = split_chunks(protected.masked, max_chars=max_chars)
    with translation_lease(cfg) as server:
        translated_parts: list[str] = []
        for chunk in chunks:
            if looks_already_japanese(chunk):
                translated_parts.append(chunk)
                continue
            ja_chunk = _translate_chunk(
                chunk,
                cfg,
                server,
                user_messages=user_msgs,
                history_pairs=running_pairs,
            )
            translated_parts.append(ja_chunk)
            chunk_en_restored, _ = restore_markdown(chunk, protected.tokens)
            chunk_ja_restored, _ = restore_markdown(ja_chunk, protected.tokens)
            running_pairs.append((chunk_en_restored, chunk_ja_restored))

        restored, missing = restore_markdown("\n\n".join(translated_parts), protected.tokens)
        if missing:
            raise TranslationError("PLaMo omitted protected Markdown from the reply")

    record_translation_pair(session_id, response_text, restored)
    store_mapping(session_id, restored, response_text)
    return restored


def translate_clarify_args(
    args: Mapping[str, Any],
    cfg: Mapping[str, Any],
    *,
    session_id: str = "",
) -> dict[str, Any] | None:
    """Translate clarify tool questions and choices into Japanese. Returns new args or None."""
    questions = args.get("questions")
    if not isinstance(questions, list) or not questions:
        return None

    # Skip the queue if the clarify text is already in Japanese.
    needs_translation = False
    for q in questions:
        if not isinstance(q, dict):
            continue
        q_text = q.get("question")
        if isinstance(q_text, str) and not looks_already_japanese(protect_markdown(q_text).masked):
            needs_translation = True
            break
        choices = q.get("choices")
        if isinstance(choices, list):
            for c in choices:
                if isinstance(c, str) and not looks_already_japanese(protect_markdown(c).masked):
                    needs_translation = True
                    break
        if needs_translation:
            break
    if not needs_translation:
        return None

    user_msgs, pairs = get_session_context_and_pairs(session_id)
    new_questions: list[Any] = []
    changed = False

    with translation_lease(cfg) as server:
        for q in questions:
            if not isinstance(q, dict):
                new_questions.append(q)
                continue
            q_copy = dict(q)
            q_text = q_copy.get("question")
            if isinstance(q_text, str):
                tr_q = _translate_short_text(q_text, cfg, server, user_messages=user_msgs, history_pairs=pairs)
                if tr_q != q_text:
                    q_copy["question"] = tr_q
                    changed = True
            choices = q_copy.get("choices")
            if isinstance(choices, list):
                new_choices: list[Any] = []
                seen: set[str] = set()
                for c in choices:
                    if not isinstance(c, str):
                        new_choices.append(c)
                        continue
                    tr_c = _translate_short_text(c, cfg, server, user_messages=user_msgs, history_pairs=pairs)
                    # Guard against duplicate/collapsed choice labels
                    if tr_c in seen:
                        tr_c = c
                    seen.add(tr_c)
                    if tr_c != c:
                        changed = True
                    new_choices.append(tr_c)
                q_copy["choices"] = new_choices
            new_questions.append(q_copy)

    if not changed:
        return None
    updated = dict(args)
    updated["questions"] = new_questions
    return updated


def _restore_assistant_entries(entries: list[Any], session_id: str) -> tuple[list[Any], int]:
    """Return ``(new_entries, restored_count)`` replacing translated Japanese assistant text with
    saved English originals. Handles Chat Completions, Anthropic content blocks, and Responses API.
    """
    restored_count = 0
    out_entries: list[Any] = []
    for item in entries:
        if not isinstance(item, dict) or item.get("role") != "assistant":
            out_entries.append(item)
            continue
        content = item.get("content")
        if isinstance(content, str) and content.strip():
            en = lookup_english(session_id, content)
            if en and en != content:
                new_item = dict(item)
                new_item["content"] = en
                out_entries.append(new_item)
                restored_count += 1
                continue
        elif isinstance(content, list):
            new_parts: list[Any] = []
            part_changed = False
            for part in content:
                if (
                    isinstance(part, dict)
                    and part.get("type") in ("text", "output_text")
                    and isinstance(part.get("text"), str)
                    and part["text"].strip()
                ):
                    en = lookup_english(session_id, part["text"])
                    if en and en != part["text"]:
                        new_part = dict(part)
                        new_part["text"] = en
                        new_parts.append(new_part)
                        part_changed = True
                        restored_count += 1
                        continue
                new_parts.append(part)
            if part_changed:
                new_item = dict(item)
                new_item["content"] = new_parts
                out_entries.append(new_item)
                continue
        out_entries.append(item)
    return out_entries, restored_count


def _system_prompt_section(session_info: Mapping[str, Any]) -> str:
    model = str(session_info.get("model", "") or "")
    provider = str(session_info.get("provider", "") or "")
    if not is_target_model(model=model, provider=provider):
        return ""
    return _SYSTEM_PROMPT_TEXT


def _on_pre_llm_call(
    model: str = "",
    session_id: str = "",
    turn_id: str = "",
    user_message: str = "",
    conversation_history: Any = None,
    **_: Any,
) -> None:
    if is_background_review_message(user_message or ""):
        _mark_skip_turn(turn_id)
        return
    record_session_model(session_id, model)
    record_user_messages(
        session_id=session_id,
        user_message=user_message,
        conversation_history=conversation_history,
    )


def _on_llm_request(
    request: Any = None,
    model: str = "",
    provider: str = "",
    session_id: str = "",
    turn_id: str = "",
    **_: Any,
) -> dict[str, Any] | None:
    if not isinstance(request, dict) or _is_skipped_turn(turn_id):
        return None
    record_session_model(session_id, model, provider)
    if not is_target_model(model=model, provider=provider):
        return None

    updated = dict(request)
    restored = 0

    msgs = request.get("messages")
    if isinstance(msgs, list):
        new_msgs, count = _restore_assistant_entries(msgs, session_id)
        if count > 0:
            updated["messages"] = new_msgs
            restored += count

    inp = request.get("input")
    if isinstance(inp, list):
        new_inp, count = _restore_assistant_entries(inp, session_id)
        if count > 0:
            updated["input"] = new_inp
            restored += count

    if restored == 0:
        return None
    return {
        "request": updated,
        "source": "plamo-translate",
        "reason": f"restored {restored} assistant message(s) to English originals",
    }


def _on_tool_request(
    tool_name: str = "",
    args: Any = None,
    session_id: str = "",
    turn_id: str = "",
    **_: Any,
) -> dict[str, Any] | None:
    if tool_name != "clarify" or not isinstance(args, dict) or _is_skipped_turn(turn_id):
        return None
    model, provider = get_session_model(session_id)
    if not is_target_model(model=model, provider=provider):
        return None
    try:
        updated_args = translate_clarify_args(args, load_config(), session_id=session_id)
    except Exception as exc:
        logger.warning("PLaMo clarify translation failed: %s", exc)
        questions = args.get("questions") or []
        for index, question in enumerate(questions):
            if isinstance(question, dict) and isinstance(question.get("question"), str):
                updated_questions = list(questions)
                updated_questions[index] = {
                    **question,
                    "question": f"{_TRANSLATION_NOTICE}\n\n{question['question']}",
                }
                return {
                    "args": {**args, "questions": updated_questions},
                    "source": "plamo-translate",
                    "reason": "PLaMo clarify translation failed",
                }
        return None
    if updated_args is None:
        return None
    return {
        "args": updated_args,
        "source": "plamo-translate",
        "reason": "translated clarify prompt and choices to Japanese",
    }


def _on_transform_llm_output(
    response_text: str = "",
    model: str = "",
    session_id: str = "",
    turn_id: str = "",
    **_: Any,
) -> str | None:
    if _is_skipped_turn(turn_id):
        return None
    session_model, provider = get_session_model(session_id)
    if not is_target_model(model=model, provider=provider if model == session_model else ""):
        return None
    try:
        return translate_reply(response_text, load_config(), session_id=session_id)
    except Exception as exc:
        logger.warning("PLaMo reply translation failed: %s", exc)
        displayed = f"{_TRANSLATION_NOTICE}\n\n{response_text}"
        store_mapping(session_id, displayed, response_text)
        return displayed


def register(ctx: Any) -> None:
    ctx.register_system_prompt_section(
        "plamo-translate.english-output",
        _system_prompt_section,
        position="after_memory",
        max_chars=800,
    )
    ctx.register_hook("pre_llm_call", _on_pre_llm_call)
    ctx.register_hook("transform_llm_output", _on_transform_llm_output, hold_stream=False)
    ctx.register_middleware("llm_request", _on_llm_request)
    ctx.register_middleware("tool_request", _on_tool_request)
