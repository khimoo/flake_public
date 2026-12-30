"""Translate between English and Japanese with PLaMo 3 Translate."""

from collections.abc import Iterable
import logging
import time

from .markdown import needs_translation, protect, restore, split_chunks, split_code
from .queue_client import Server, TranslationError, request_json

# A failure leaves at most this much of a text in its original language.
_MAX_CHUNK_CHARS = 1800
_TEMPLATE_TOKENS = 96

logger = logging.getLogger(__name__)


def _tokens(text: str) -> int:
    """Estimate on the high side, so that a request never exceeds the context."""
    ascii_chars = sum(ch.isascii() for ch in text)
    return int(ascii_chars / 3 + (len(text) - ascii_chars) / 1.4) + 12


def _without_tags(text: str) -> str:
    # The chat template rejects PLaMo's own tags in the text.
    return text.replace("<|plamo:", "<| plamo:")


class Translator:
    """Translates one text, or the parts of one, to target, "ja" or "en".

    In a conversation, said holds the messages that the text answers, newest first, and pairs the earlier translations, oldest
    first. The pairs and the earlier parts of the text are examples for the later parts."""

    def __init__(
        self,
        server: Server,
        deadline: float,
        target: str = "ja",
        said: Iterable[str] = (),
        pairs: Iterable[tuple[str, str]] = (),
    ):
        self._server = server
        self._deadline = deadline
        self._pairs = list(pairs)
        self._target = target
        self.new_pairs: list[tuple[str, str]] = []
        self.failures = 0
        """How many parts stay in their original language because their translation failed."""
        self._said = ""
        budget = server.context_tokens // 2
        for message in map(_without_tags, said):
            if not self._said:
                # Even when the newest message is a long paste, its beginning says what the text is about.
                message = message[: int((budget - _tokens("")) * 1.4)]
            budget -= _tokens(message)
            if budget < 0:
                break
            self._said = f"{message}\n{self._said}"

    def _request(self, text: str) -> str:
        remaining = self._deadline - time.monotonic()
        if remaining <= 0:
            raise TranslationError("no time left")
        size = _tokens(text)
        reply_tokens = max(256, int(size * 1.5) + 128)
        budget = min(self._server.context_tokens, self._server.size - _TEMPLATE_TOKENS - size - reply_tokens)
        options = {"source_lang": "ja" if self._target == "en" else "en", "target_lang": self._target}
        if self._said and (budget := budget - _tokens(self._said)) >= 0:
            options["context"] = self._said
        messages = [{"role": "user", "content": text}]
        for source, translation in reversed(self._pairs + self.new_pairs):
            budget -= _tokens(source) + _tokens(translation)
            if budget < 0:
                break
            messages[:0] = [{"role": "user", "content": source}, {"role": "assistant", "content": translation}]
        body = request_json(self._server.port, "POST", "/v1/chat/completions", min(remaining, self._server.timeout), {
            "model": "plamo-3-translate",
            "messages": messages,
            "chat_template_kwargs": options,
            "temperature": 0,
            "max_tokens": reply_tokens,
            "stop": ["<|plamo:tag|>", "<|plamo:bos|>"],
        })
        choice = body["choices"][0]
        if choice.get("finish_reason") == "length":
            raise TranslationError("the translation was cut off")
        translation = choice["message"]["content"].strip()
        if not translation:
            raise TranslationError("the translation is empty")
        return translation

    def _keep(self, text: str, reason: object) -> str:
        logger.warning("Showing the original of one part: %s", reason)
        self.failures += 1
        return text

    def _prose(self, text: str) -> str:
        """Translate one chunk. Return the original when that fails, so that the rest is still translated."""
        protected, kept = protect(_without_tags(text.strip()))
        if not needs_translation(protected, self._target):
            return text
        try:
            translation = self._request(protected)
        except (TranslationError, LookupError) as error:
            return self._keep(text, error)
        restored = restore(translation, kept)
        if restored is None:
            return self._keep(text, "the translation lost code or a link")
        self.new_pairs.append((protected, translation))
        start = len(text) - len(text.lstrip())
        return text[:start] + restored + text[len(text.rstrip()):]

    def markdown(self, text: str, fence: str = "") -> str:
        runs, _ = split_code(text, fence)
        return "".join(
            run if is_code else "".join(map(self._prose, split_chunks(run, _MAX_CHUNK_CHARS)))
            for is_code, run in runs
        )
