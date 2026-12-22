#!/usr/bin/env python3
"""OpenAI-compatible local fallback router:
Primary:  Colab Muse Glimmer 1.5 (configured dynamically in ~/.cache/colab-glimmer/endpoint.json)
Fallback: Local PolyStrata Qwen4-35B-A3B (default http://127.0.0.1:8080)

Uses only Python 3 stdlib and forwards SSE streaming responses chunk-by-chunk.
If Colab is unconfigured, unreachable, times out on connect, or returns 401/403/404/429/5xx,
the request falls back to the local backend and enters a short cooldown.
"""
from __future__ import annotations

import http.client
import json
import os
import ssl
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

HOST = os.environ.get("LLM_ROUTER_HOST", "127.0.0.1")
PORT = int(os.environ.get("LLM_ROUTER_PORT", "8082"))
ENDPOINT_FILE = Path(
    os.environ.get("COLAB_GLIMMER_ENDPOINT_FILE", str(Path.home() / ".cache/colab-glimmer/endpoint.json"))
)
FALLBACK_BASE = os.environ.get("LOCAL_QWEN4_BASE", "http://127.0.0.1:8080")
FALLBACK_MODEL = os.environ.get("LOCAL_QWEN4_MODEL", "qwen4-35b-a3b-gsq-rco-iq3_xxs")
ROUTER_MODEL_ID = os.environ.get("LLM_ROUTER_MODEL_ID", "glimmer-or-qwen4")
CONNECT_TIMEOUT_S = float(os.environ.get("COLAB_CONNECT_TIMEOUT_S", "6"))
COOLDOWN_S = float(os.environ.get("COLAB_COOLDOWN_S", "30"))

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
    ) -> None:
        self.endpoint_file = endpoint_file
        self.fallback_base = fallback_base.rstrip("/")
        self.fallback_model = fallback_model
        self.router_model_id = router_model_id
        self.connect_timeout_s = connect_timeout_s
        self.cooldown_s = cooldown_s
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
                                "id": state.router_model_id,
                                "object": "model",
                                "owned_by": "local-router",
                                "context_length": 131072,
                                "max_model_len": 131072,
                                "max_context_length": 131072,
                            }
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

            candidates: list[tuple[str, str, str, str]] = []
            colab = state.load_colab_endpoint()
            now = time.time()
            with state.lock:
                in_cooldown = now < state.colab_down_until

            if colab and not in_cooldown:
                candidates.append(("colab-glimmer", colab["base_url"], colab["api_key"], colab["model"]))
            candidates.append(("local-qwen4", state.fallback_base, "", state.fallback_model))

            last_err = None
            for idx, (label, base_url, api_key, target_model) in enumerate(candidates):
                is_primary = label == "colab-glimmer"
                has_next = idx + 1 < len(candidates)

                fwd_payload = dict(payload)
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
                    if is_primary and has_next and should_fallback_status(resp.status):
                        err_body = resp.read(512).decode("utf-8", errors="replace")
                        conn.close()
                        conn = None
                        with state.lock:
                            state.colab_down_until = time.time() + state.cooldown_s
                        log(
                            f"Colab returned HTTP {resp.status} ({err_body[:120]!r}); "
                            f"cooling down {state.cooldown_s}s -> falling back to local-qwen4"
                        )
                        continue

                    with state.lock:
                        state.last_backend = label
                    log(f"POST {self.path} -> {label} (HTTP {resp.status})")

                    self.send_response(resp.status)
                    self.send_header("X-LLM-Backend", label)
                    is_chunked = False
                    has_length = False
                    for k, v in resp.getheaders():
                        kl = k.lower()
                        if kl in HOP_BY_HOP:
                            if kl == "transfer-encoding" and "chunked" in v.lower():
                                is_chunked = True
                            continue
                        if kl == "content-length":
                            has_length = True
                        self.send_header(k, v)

                    if is_chunked or not has_length:
                        self.send_header("Transfer-Encoding", "chunked")
                        self.end_headers()
                        while True:
                            chunk = resp.read1(4096) if hasattr(resp, "read1") else resp.read(4096)
                            if not chunk:
                                break
                            self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii") + chunk + b"\r\n")
                            self.wfile.flush()
                        self.wfile.write(b"0\r\n\r\n")
                        self.wfile.flush()
                    else:
                        self.end_headers()
                        while True:
                            chunk = resp.read(8192)
                            if not chunk:
                                break
                            self.wfile.write(chunk)
                            self.wfile.flush()
                    conn.close()
                    return
                except Exception as e:
                    last_err = f"{label}: {e}"
                    if conn is not None:
                        try:
                            conn.close()
                        except Exception:
                            pass
                    if is_primary and has_next:
                        with state.lock:
                            state.colab_down_until = time.time() + state.cooldown_s
                        log(f"Colab unreachable ({e}); cooling down {state.cooldown_s}s -> falling back to local-qwen4")
                        continue
                    log(f"ERROR: {last_err}")
                    self._send_json(502, {"error": {"message": f"All backends failed: {last_err}"}})
                    return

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
