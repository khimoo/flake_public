#!/usr/bin/env python3
"""OpenAI-compatible local fallback router:
Primary:  Colab Muse Glimmer 1.5 (configured dynamically in ~/.cache/colab-glimmer/endpoint.json)
Fallback: Local PolyStrata Qwen4-35B-A3B (default http://127.0.0.1:8080)

Uses only Python 3 stdlib and forwards SSE streaming responses chunk-by-chunk.
If Colab is unconfigured, unreachable, times out on connect, or returns 401/403/404/429/5xx,
the request falls back to the local backend and enters a short cooldown.

A client that names one of PINNED_MODELS gets that backend only, never the other one.

Chat requests whose prompt outgrows the backend get their old tool outputs masked first
(mask_old_tool_outputs).
"""
from __future__ import annotations

import http.client
import json
import os
import re
import ssl
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import NamedTuple
from urllib.parse import urlparse

HOST = os.environ.get("LLM_ROUTER_HOST", "127.0.0.1")
PORT = int(os.environ.get("LLM_ROUTER_PORT", "8082"))
ENDPOINT_FILE = Path(
    os.environ.get("COLAB_GLIMMER_ENDPOINT_FILE", str(Path.home() / ".cache/colab-glimmer/endpoint.json"))
)
FALLBACK_BASE = os.environ.get("LOCAL_QWEN4_BASE", "http://127.0.0.1:8080")
FALLBACK_MODEL = os.environ.get("LOCAL_QWEN4_MODEL", "qwen4-35b-a3b-gsq-rco-iq3_xxs")
ROUTER_MODEL_ID = os.environ.get("LLM_ROUTER_MODEL_ID", "glimmer-or-qwen4")
COLAB = "colab-glimmer"
LOCAL = "local-qwen4"
PINNED_MODELS = (COLAB, LOCAL)
CONNECT_TIMEOUT_S = float(os.environ.get("COLAB_CONNECT_TIMEOUT_S", "6"))
COOLDOWN_S = float(os.environ.get("COLAB_COOLDOWN_S", "30"))
CONTEXT_LENGTH = int(os.environ.get("LLM_ROUTER_CONTEXT_LENGTH", "65536"))


class MaskLimits(NamedTuple):
    """Estimated prompt tokens at which masking starts, and down to which it masks."""

    trigger: int
    target: int


MASK_LIMITS = {
    COLAB: MaskLimits(
        int(os.environ.get("COLAB_GLIMMER_MASK_TRIGGER_TOKENS", "44000")),
        int(os.environ.get("COLAB_GLIMMER_MASK_TARGET_TOKENS", "26000")),
    ),
    LOCAL: MaskLimits(
        int(os.environ.get("LOCAL_QWEN4_MASK_TRIGGER_TOKENS", "28000")),
        int(os.environ.get("LOCAL_QWEN4_MASK_TARGET_TOKENS", "16000")),
    ),
}
MASK_HEAD_CHARS = 200
NON_TEXT_BLOCK_TOKENS = 1000

HOP_BY_HOP = frozenset(
    {
        "transfer-encoding",
        "connection",
        "keep-alive",
        "proxy-authenticate",
        "proxy-authorization",
        "te",
        "trailers",
        "upgrade",
        "server",
        "date",
    }
)


class RouterState:
    def __init__(
        self,
        endpoint_file: Path = ENDPOINT_FILE,
        fallback_base: str = FALLBACK_BASE,
        fallback_model: str = FALLBACK_MODEL,
        router_model_id: str = ROUTER_MODEL_ID,
        connect_timeout_s: float = CONNECT_TIMEOUT_S,
        cooldown_s: float = COOLDOWN_S,
        context_length: int = CONTEXT_LENGTH,
        mask_limits: dict[str, MaskLimits] = MASK_LIMITS,
    ) -> None:
        self.endpoint_file = endpoint_file
        self.fallback_base = fallback_base.rstrip("/")
        self.fallback_model = fallback_model
        self.router_model_id = router_model_id
        self.connect_timeout_s = connect_timeout_s
        self.cooldown_s = cooldown_s
        self.context_length = context_length
        self.mask_limits = mask_limits
        self.lock = threading.Lock()
        self.colab_down_until = 0.0
        self.last_backend = "none"

    def load_colab_endpoint(self) -> dict | None:
        try:
            if not self.endpoint_file.is_file():
                return None
            data = json.loads(self.endpoint_file.read_text(encoding="utf-8"))
            base_url = (data.get("base_url") or "").strip().rstrip("/")
            if not base_url:
                return None
            return {
                "base_url": base_url,
                "api_key": (data.get("api_key") or "").strip(),
                "model": (data.get("model") or "muse-glimmer-1.5").strip(),
            }
        except Exception as e:
            log(f"WARN: failed to read {self.endpoint_file}: {e}")
            return None


def log(msg: str) -> None:
    print(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {msg}", flush=True)


def error_snippet(body: bytes, api_key: str) -> str:
    text = body.decode("utf-8", errors="replace")
    if api_key:
        text = text.replace(api_key, "[redacted]")
    text = re.sub(r"(?i)\bsk-[\w-]+|\bbearer\s+\S+", "[redacted]", text)
    return " ".join(text.split())[:200]


def estimate_tokens(value: object) -> int:
    """Upper-bound guess: UTF-8 bytes / 3, i.e. 3 ASCII characters or 1 Japanese character per token."""
    text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
    return len(text.encode("utf-8", "surrogatepass")) // 3 + 1


def content_blocks(message: dict) -> list:
    content = message.get("content")
    return content if isinstance(content, list) else [{"type": "text", "text": content or ""}]


def is_text(block: object) -> bool:
    return isinstance(block, dict) and isinstance(block.get("text"), str)


def message_tokens(message: dict) -> int:
    return estimate_tokens({k: v for k, v in message.items() if k != "content"}) + sum(
        estimate_tokens(b["text"]) if is_text(b) else NON_TEXT_BLOCK_TOKENS for b in content_blocks(message)
    )


def mask_tool_message(message: dict, min_tool_chars: int) -> dict:
    """The message with its text cut to a head snippet, or the same object when it is short enough."""
    blocks = content_blocks(message)
    text = "\n".join(b["text"] for b in blocks if is_text(b))
    if len(text) <= min_tool_chars:
        return message
    head = text[:MASK_HEAD_CHARS]
    masked = f"{head}\n[omitted {len(text) - len(head)} chars of earlier tool output by llm-fallback-router]"
    if isinstance(message["content"], str):
        return {**message, "content": masked}
    return {**message, "content": [{"type": "text", "text": masked}, *(b for b in blocks if not is_text(b))]}


def mask_old_tool_outputs(
    messages: list[dict],
    *,
    trigger_tokens: int,
    target_tokens: int,
    keep_recent_messages: int = 6,
    min_tool_chars: int = 400,
) -> list[dict]:
    """Shorten the oldest tool outputs once the estimated prompt exceeds trigger_tokens.

    Clients resend the whole unmasked history, so the messages are replayed in arrival order: each time
    the running total passes trigger_tokens, the oldest outputs are masked down to target_tokens. Masking
    only the final list instead would mask one more message on every turn, and each time discard the
    backend's KV cache from that message on.
    """
    out = list(messages)
    total = 0
    oldest = 0  # every message before this index is already masked or not maskable
    for arrived, message in enumerate(messages, start=1):
        total += message_tokens(message)
        if total <= trigger_tokens:
            continue
        while total > target_tokens and oldest < arrived - keep_recent_messages:
            if out[oldest].get("role") == "tool":
                masked = mask_tool_message(out[oldest], min_tool_chars)
                total += message_tokens(masked) - message_tokens(out[oldest])
                out[oldest] = masked
            oldest += 1
    return out


def fit_payload(payload: dict, label: str, limits: MaskLimits) -> dict:
    messages = payload.get("messages")
    if not isinstance(messages, list) or not all(isinstance(m, dict) for m in messages):
        return payload  # the backend answers the malformed request
    # Tool definitions are part of the prompt. The cap keeps a large tool set from masking everything.
    reserved = min(estimate_tokens(payload["tools"]) if payload.get("tools") else 0, limits.target // 2)
    masked = mask_old_tool_outputs(
        messages, trigger_tokens=limits.trigger - reserved, target_tokens=limits.target - reserved
    )
    count = sum(a is not b for a, b in zip(messages, masked))
    if count == 0:
        return payload
    before, after = (reserved + sum(map(message_tokens, ms)) for ms in (messages, masked))
    log(f"masked {count} old tool outputs for {label}: ~{before} -> ~{after} estimated tokens")
    return {**payload, "messages": masked}


def open_upstream(
    base_url: str,
    path: str,
    method: str,
    body: bytes | None,
    headers: dict[str, str],
    connect_timeout: float,
):
    parsed = urlparse(base_url)
    is_https = parsed.scheme == "https"
    host = parsed.hostname
    port = parsed.port or (443 if is_https else 80)
    prefix = parsed.path.rstrip("/")
    full_path = prefix + path

    if is_https:
        ctx = ssl.create_default_context()
        conn = http.client.HTTPSConnection(host, port, timeout=connect_timeout, context=ctx)
    else:
        conn = http.client.HTTPConnection(host, port, timeout=connect_timeout)

    conn.connect()
    conn.sock.settimeout(None)
    conn.request(method, full_path, body=body, headers=headers)
    resp = conn.getresponse()
    return conn, resp


def should_fallback_status(status: int) -> bool:
    return status in (401, 403, 404, 408, 429, 500, 502, 503, 504, 520, 521, 522, 523, 524, 530)


def make_handler(state: RouterState):
    class RouterHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt: str, *args) -> None:
            pass

        def handle(self) -> None:
            # Upstream errors are handled where they occur, so these come from the client's socket.
            try:
                super().handle()
            except (BrokenPipeError, ConnectionResetError):
                log("client disconnected")

        def _send_json(self, status: int, obj: dict, extra_headers: dict[str, str] | None = None) -> None:
            raw = json.dumps(obj, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            if extra_headers:
                for k, v in extra_headers.items():
                    self.send_header(k, v)
            self.end_headers()
            self.wfile.write(raw)

        def do_GET(self) -> None:
            if self.path in ("/health", "/"):
                colab = state.load_colab_endpoint()
                with state.lock:
                    cooldown_rem = max(0.0, state.colab_down_until - time.time())
                    last = state.last_backend
                self._send_json(
                    200,
                    {
                        "status": "ok",
                        "service": "llm-fallback-router",
                        "model": state.router_model_id,
                        "colab_configured": colab is not None,
                        "colab_base_url": colab["base_url"] if colab else None,
                        "colab_cooldown_remaining_s": round(cooldown_rem, 1),
                        "fallback_base_url": state.fallback_base,
                        "fallback_model": state.fallback_model,
                        "last_backend": last,
                    },
                )
                return

            if self.path in ("/v1/models", "/models"):
                self._send_json(
                    200,
                    {
                        "object": "list",
                        "data": [
                            {
                                "id": model_id,
                                "object": "model",
                                "owned_by": "local-router",
                                "context_length": state.context_length,
                                "max_model_len": state.context_length,
                                "max_context_length": state.context_length,
                            }
                            for model_id in (state.router_model_id, *PINNED_MODELS)
                        ],
                    },
                )
                return

            self._send_json(404, {"error": {"message": f"Not found: {self.path}"}})

        def do_POST(self) -> None:
            content_len = int(self.headers.get("Content-Length", "0"))
            raw_body = self.rfile.read(content_len) if content_len > 0 else b""

            try:
                payload = json.loads(raw_body.decode("utf-8")) if raw_body else {}
            except Exception:
                self._send_json(400, {"error": {"message": "Invalid JSON body"}})
                return

            requested = payload.get("model") if isinstance(payload, dict) else None
            candidates: list[tuple[str, str, str, str]] = []
            if requested != LOCAL:
                colab = state.load_colab_endpoint()
                with state.lock:
                    in_cooldown = time.time() < state.colab_down_until
                if colab and (requested == COLAB or not in_cooldown):
                    candidates.append((COLAB, colab["base_url"], colab["api_key"], colab["model"]))
            if requested != COLAB:
                candidates.append((LOCAL, state.fallback_base, "", state.fallback_model))
            if not candidates:
                log(f"POST {self.path} -> {COLAB} is not configured")
                message = f"{COLAB} is not running: start the Colab notebook and run `colab-glimmer set`, or choose another model"
                # A client retries a 503, but only the user can start Colab.
                self._send_json(404, {"error": {"message": message, "code": "model_not_found"}})
                return

            for idx, (label, base_url, api_key, target_model) in enumerate(candidates):
                is_primary = label == COLAB
                has_next = idx + 1 < len(candidates)

                fwd_payload = dict(payload)
                if self.path.split("?")[0].endswith("/chat/completions"):
                    fwd_payload = fit_payload(fwd_payload, label, state.mask_limits[label])
                if "model" in fwd_payload:
                    fwd_payload["model"] = target_model
                fwd_body = json.dumps(fwd_payload, ensure_ascii=False).encode("utf-8")

                fwd_headers = {
                    "Content-Type": "application/json",
                    "Content-Length": str(len(fwd_body)),
                    "Accept": self.headers.get("Accept", "*/*"),
                }
                if api_key:
                    fwd_headers["Authorization"] = f"Bearer {api_key}"

                conn = None
                try:
                    conn, resp = open_upstream(
                        base_url,
                        self.path,
                        "POST",
                        fwd_body,
                        fwd_headers,
                        state.connect_timeout_s if is_primary else 10.0,
                    )
                    # An error body is read whole, so its snippet can be logged before it is relayed.
                    err_body = resp.read() if resp.status >= 400 else None
                except Exception as e:
                    if conn is not None:
                        conn.close()
                    err = f"{label}: {e}"
                    if is_primary and has_next:
                        with state.lock:
                            state.colab_down_until = time.time() + state.cooldown_s
                        log(f"Colab unreachable ({e}); cooling down {state.cooldown_s}s -> falling back to local-qwen4")
                        continue
                    log(f"ERROR: {err}")
                    self._send_json(502, {"error": {"message": f"All backends failed: {err}"}})
                    return

                try:
                    if err_body is not None and is_primary and has_next and should_fallback_status(resp.status):
                        with state.lock:
                            state.colab_down_until = time.time() + state.cooldown_s
                        log(
                            f"Colab returned HTTP {resp.status} ({error_snippet(err_body, api_key)!r}); "
                            f"cooling down {state.cooldown_s}s -> falling back to local-qwen4"
                        )
                        continue

                    with state.lock:
                        state.last_backend = label
                    detail = "" if err_body is None else f": {error_snippet(err_body, api_key)!r}"
                    log(f"POST {self.path} -> {label} (HTTP {resp.status}){detail}")
                    self._relay(resp, label, err_body)
                finally:
                    conn.close()
                return

        def _relay(self, resp: http.client.HTTPResponse, label: str, err_body: bytes | None) -> None:
            self.send_response(resp.status)
            self.send_header("X-LLM-Backend", label)
            has_length = False
            for k, v in resp.getheaders():
                kl = k.lower()
                if kl in HOP_BY_HOP or (kl == "content-length" and err_body is not None):
                    continue
                if kl == "content-length":
                    has_length = True
                self.send_header(k, v)

            if err_body is not None:
                self.send_header("Content-Length", str(len(err_body)))
                self.end_headers()
                self.wfile.write(err_body)
                return

            if not has_length:
                self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            while True:
                try:
                    chunk = resp.read1(8192)
                except (OSError, http.client.HTTPException) as e:
                    # The response has started: closing the connection is the only way left to report this.
                    log(f"ERROR: {label} broke off mid-response: {e!r}")
                    self.close_connection = True
                    return
                if not chunk:
                    break
                self.wfile.write(chunk if has_length else f"{len(chunk):x}\r\n".encode("ascii") + chunk + b"\r\n")
            if not has_length:
                self.wfile.write(b"0\r\n\r\n")

    return RouterHandler


def main() -> None:
    state = RouterState()
    server = ThreadingHTTPServer((HOST, PORT), make_handler(state))
    log(
        f"llm-fallback-router listening on http://{HOST}:{PORT} "
        f"(primary={state.endpoint_file}, fallback={state.fallback_base})"
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
