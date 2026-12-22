import importlib.util
import json
import os
import subprocess
import tempfile
import threading
import unittest
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

spec = importlib.util.spec_from_file_location("router", os.environ["ROUTER_UNDER_TEST"])
router = importlib.util.module_from_spec(spec)
spec.loader.exec_module(router)


def start_mock(handler_cls):
    srv = ThreadingHTTPServer(("127.0.0.1", 0), handler_cls)
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    return srv, f"http://127.0.0.1:{srv.server_address[1]}"


class FallbackRouterTest(unittest.TestCase):
    def test_primary_colab_used_when_healthy(self):
        seen = {}

        class ColabMock(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                seen["auth"] = self.headers.get("Authorization")
                seen["model"] = body.get("model")
                out = json.dumps({"ok": True, "backend": "colab"}).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)

        class QwenMock(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                self.send_response(500)
                self.end_headers()

        colab_srv, colab_url = start_mock(ColabMock)
        qwen_srv, qwen_url = start_mock(QwenMock)
        with tempfile.TemporaryDirectory() as td:
            ep = Path(td) / "endpoint.json"
            ep.write_text(json.dumps({"base_url": colab_url, "api_key": "sk-test", "model": "muse-glimmer-1.5"}))
            state = router.RouterState(endpoint_file=ep, fallback_base=qwen_url, fallback_model="qwen4-local")
            r_srv, r_url = start_mock(router.make_handler(state))
            try:
                req = urllib.request.Request(
                    f"{r_url}/v1/chat/completions",
                    data=json.dumps({"model": "glimmer-or-qwen4", "messages": []}).encode(),
                    headers={"Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=5) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.headers.get("X-LLM-Backend"), "colab-glimmer")
                    data = json.loads(resp.read())
                    self.assertEqual(data["backend"], "colab")
                self.assertEqual(seen["auth"], "Bearer sk-test")
                self.assertEqual(seen["model"], "muse-glimmer-1.5")
            finally:
                r_srv.shutdown()
                colab_srv.shutdown()
                qwen_srv.shutdown()

    def test_falls_back_to_local_qwen4_on_colab_502_and_streams(self):
        seen = {}

        class BrokenColab(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                self.send_response(502)
                self.end_headers()
                self.wfile.write(b"bad gateway")

        class StreamingQwen(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                seen["model"] = body.get("model")
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                for chunk in (b"data: {\"delta\":\"hi\"}\n\n", b"data: [DONE]\n\n"):
                    self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii") + chunk + b"\r\n")
                    self.wfile.flush()
                self.wfile.write(b"0\r\n\r\n")
                self.wfile.flush()

        colab_srv, colab_url = start_mock(BrokenColab)
        qwen_srv, qwen_url = start_mock(StreamingQwen)
        with tempfile.TemporaryDirectory() as td:
            ep = Path(td) / "endpoint.json"
            ep.write_text(json.dumps({"base_url": colab_url, "api_key": "sk-test", "model": "muse-glimmer-1.5"}))
            state = router.RouterState(endpoint_file=ep, fallback_base=qwen_url, fallback_model="qwen4-local")
            r_srv, r_url = start_mock(router.make_handler(state))
            try:
                req = urllib.request.Request(
                    f"{r_url}/v1/chat/completions",
                    data=json.dumps({"model": "glimmer-or-qwen4", "stream": True, "messages": []}).encode(),
                    headers={"Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=5) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.headers.get("X-LLM-Backend"), "local-qwen4")
                    body = resp.read().decode()
                    self.assertIn("data: [DONE]", body)
                self.assertEqual(seen["model"], "qwen4-local")
            finally:
                r_srv.shutdown()
                colab_srv.shutdown()
                qwen_srv.shutdown()


class ColabGlimmerCliTest(unittest.TestCase):
    def _run_cli(self, xdg_cache: Path, *args: str) -> subprocess.CompletedProcess:
        env = dict(os.environ)
        env["XDG_CACHE_HOME"] = str(xdg_cache)
        env["LLM_ROUTER_URL"] = "http://127.0.0.1:1"
        return subprocess.run(
            ["bash", os.environ["COLAB_GLIMMER_UNDER_TEST"], *args],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_stop_sends_authenticated_shutdown_and_clears_endpoint(self):
        seen = {}

        class ControlMock(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                seen["path"] = self.path
                seen["auth"] = self.headers.get("Authorization")
                out = b'{"status":"shutting_down"}'
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)

        srv, url = start_mock(ControlMock)
        try:
            with tempfile.TemporaryDirectory() as td:
                cache = Path(td)
                ep = cache / "colab-glimmer" / "endpoint.json"
                ep.parent.mkdir(parents=True)
                ep.write_text(json.dumps({"base_url": url, "api_key": "sk-secret-test", "model": "muse-glimmer-1.5"}))
                res = self._run_cli(cache, "stop")
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertEqual(seen["path"], "/_control/shutdown")
                self.assertEqual(seen["auth"], "Bearer sk-secret-test")
                self.assertFalse(ep.exists())
                self.assertNotIn("sk-secret-test", res.stdout + res.stderr)
        finally:
            srv.shutdown()

    def test_stop_if_idle_keeps_endpoint_when_busy_409(self):
        seen = {}

        class BusyControlMock(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                seen["path"] = self.path
                out = b'{"status":"busy","active_requests":1}'
                self.send_response(409)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)

        srv, url = start_mock(BusyControlMock)
        try:
            with tempfile.TemporaryDirectory() as td:
                cache = Path(td)
                ep = cache / "colab-glimmer" / "endpoint.json"
                ep.parent.mkdir(parents=True)
                ep.write_text(json.dumps({"base_url": url, "api_key": "sk-secret-test", "model": "muse-glimmer-1.5"}))
                res = self._run_cli(cache, "stop", "--if-idle")
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertEqual(seen["path"], "/_control/shutdown?if_idle=1")
                self.assertTrue(ep.exists())
                self.assertIn("busy", res.stdout)
        finally:
            srv.shutdown()


if __name__ == "__main__":
    unittest.main()
