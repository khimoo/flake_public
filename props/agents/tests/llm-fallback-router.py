import contextlib
import http.client
import importlib.util
import io
import json
import os
import shutil
import socket
import struct
import subprocess
import tempfile
import threading
import time
import unittest
import urllib.error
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
        state = router.RouterState(colab_base=colab_url, fallback_base=qwen_url, fallback_model="qwen4-local")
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
        state = router.RouterState(colab_base=colab_url, fallback_base=qwen_url, fallback_model="qwen4-local")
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


def tool_loop(turns, output="x" * 3000):
    """A system prompt, a task, and turns of one tool call and its output (about 1000 tokens each)."""
    messages = [{"role": "system", "content": "s" * 3000}, {"role": "user", "content": "u" * 3000}]
    for i in range(turns):
        call = {"id": f"c{i}", "type": "function", "function": {"name": "read", "arguments": "{}"}}
        messages.append({"role": "assistant", "content": "a" * 600, "tool_calls": [call]})
        messages.append({"role": "tool", "tool_call_id": f"c{i}", "content": output})
    return messages


def masked_indexes(before, after):
    return [i for i, (a, b) in enumerate(zip(before, after, strict=True)) if a != b]


class MaskOldToolOutputsTest(unittest.TestCase):
    def mask(self, messages, trigger=20000, target=10000):
        return router.mask_old_tool_outputs(messages, trigger_tokens=trigger, target_tokens=target)

    def test_untouched_up_to_the_trigger(self):
        messages = tool_loop(10)
        self.assertEqual(self.mask(messages), messages)

    def test_masks_the_oldest_tool_outputs_and_stops_at_the_target(self):
        messages = next(m for n in range(1, 50) if sum(map(router.message_tokens, m := tool_loop(n))) > 20000)
        out = self.mask(messages)
        changed = masked_indexes(messages, out)
        tools = [i for i, m in enumerate(messages) if m["role"] == "tool"]
        self.assertEqual(changed, tools[: len(changed)])
        self.assertLess(changed[-1], len(messages) - 6)
        for i in changed:
            self.assertLess(len(out[i]["content"]), 400)
            self.assertIn("[omitted 2800 chars", out[i]["content"])
            self.assertEqual(out[i]["tool_call_id"], messages[i]["tool_call_id"])
        total = sum(map(router.message_tokens, out))
        self.assertLessEqual(total, 10000)
        # Unmasking the last one would exceed the target again.
        self.assertGreater(total + 900, 10000)

    def test_protected_messages_survive_when_the_target_is_out_of_reach(self):
        messages = tool_loop(20)
        messages[3]["content"] = "short"
        out = self.mask(messages, trigger=100, target=1)
        expected = [i for i in range(5, len(messages) - 6) if messages[i]["role"] == "tool"]
        self.assertEqual(masked_indexes(messages, out), expected)

    def test_a_growing_history_keeps_the_masked_prefix(self):
        messages = tool_loop(40)
        previous = self.mask(messages[:2])
        rewrites = 0
        for end in range(4, len(messages) + 1, 2):
            current = self.mask(messages[:end])
            self.assertLessEqual(sum(map(router.message_tokens, current)), 20000)
            rewrites += current[: len(previous)] != previous
            previous = current
        # 40 turns of about 1200 tokens cross the band between target and trigger a few times, not on every turn.
        self.assertGreater(rewrites, 1)
        self.assertLess(rewrites, 10)

    def test_text_blocks_and_japanese(self):
        image = {"type": "image_url", "image_url": {"url": "data:"}}
        output = [{"type": "text", "text": "あ" * 500}, image, {"type": "text", "text": "い" * 500}]
        messages = tool_loop(30, output)
        out = self.mask(messages)
        text, kept = out[3]["content"]
        self.assertEqual(kept, image)
        self.assertTrue(text["text"].startswith("あ" * 200 + "\n[omitted 801 chars"))
        self.assertEqual(out[-1], messages[-1])


class RouterLimitsTest(unittest.TestCase):
    """The router in front of one mock that plays both backends."""

    def setUp(self):
        self.seen = []
        self.status, self.reply = 200, b'{"ok": true}'
        test = self

        class Backend(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                test.seen.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                test.respond(self)

        self.backend, backend_url = start_mock(Backend)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.started = Path(tmp.name) / "started"
        self.state = router.RouterState(
            colab_base=backend_url, colab_start=("touch", str(self.started)), fallback_base=backend_url
        )
        self.server, self.url = start_mock(router.make_handler(self.state))
        for srv in (self.backend, self.server):
            self.addCleanup(srv.server_close)
            self.addCleanup(srv.shutdown)
        self.log = io.StringIO()
        self.stderr = io.StringIO()
        for redirect in (contextlib.redirect_stdout(self.log), contextlib.redirect_stderr(self.stderr)):
            redirect.__enter__()
            self.addCleanup(redirect.__exit__, None, None, None)

    def respond(self, handler):
        handler.send_response(self.status)
        handler.send_header("Content-Length", str(len(self.reply)))
        handler.end_headers()
        handler.wfile.write(self.reply)

    def post(self, payload):
        req = urllib.request.Request(f"{self.url}/v1/chat/completions", data=json.dumps(payload).encode())
        with urllib.request.urlopen(req, timeout=5) as resp:
            return resp.read()

    def wait_for_log(self, text):
        deadline = time.time() + 5
        while text not in self.log.getvalue() and time.time() < deadline:
            time.sleep(0.02)
        self.assertIn(text, self.log.getvalue())

    def test_models_advertise_the_l4_context(self):
        with urllib.request.urlopen(f"{self.url}/v1/models", timeout=5) as resp:
            models = json.loads(resp.read())["data"]
        self.assertEqual([m["id"] for m in models], ["glimmer-or-qwen4", "colab-glimmer", "local-qwen4"])
        for model in models:
            for key in ("context_length", "max_model_len", "max_context_length"):
                self.assertEqual(model[key], 65536)

    def test_a_named_backend_is_the_only_one_used(self):
        self.post({"model": "local-qwen4", "messages": []})
        self.assertEqual(self.seen.pop()["model"], self.state.fallback_model)

        # The automatic choice puts Colab in cooldown and goes on to the local model.
        self.status = 503
        for model, tried in (("colab-glimmer", ["muse-glimmer-1.5"]), ("glimmer-or-qwen4", ["muse-glimmer-1.5", self.state.fallback_model])):
            with self.assertRaises(urllib.error.HTTPError) as caught:
                self.post({"model": model, "messages": []})
            caught.exception.close()
            self.assertEqual([p["model"] for p in self.seen], tried)
            self.seen.clear()

        self.status = 200
        self.post({"model": "colab-glimmer", "messages": []})
        self.assertEqual(self.seen.pop()["model"], "muse-glimmer-1.5")

    def test_only_naming_colab_starts_it(self):
        for model in ("glimmer-or-qwen4", "local-qwen4"):
            self.post({"model": model, "messages": []})
        self.assertFalse(self.started.exists())
        self.post({"model": "colab-glimmer", "messages": []})
        self.assertTrue(self.started.exists())

    def test_colab_by_name_reports_that_it_did_not_start(self):
        self.state.colab_start = ("false",)
        with self.assertRaises(urllib.error.HTTPError) as caught:
            self.post({"model": "colab-glimmer", "messages": []})
        with caught.exception as e:
            self.assertEqual(e.code, 404)
            self.assertIn("could not start", json.loads(e.read())["error"]["message"])
        self.assertEqual(self.seen, [])

    def test_the_automatic_choice_uses_the_local_model_while_colab_is_off(self):
        with socket.socket() as closed:
            closed.bind(("127.0.0.1", 0))
            self.state.colab_base = "http://127.0.0.1:%d" % closed.getsockname()[1]
        self.post({"model": "glimmer-or-qwen4", "messages": []})
        self.assertEqual([p["model"] for p in self.seen], [self.state.fallback_model])

    def test_each_backend_has_its_own_threshold(self):
        # Between the thresholds of the two backends.
        messages = tool_loop(28)
        self.post({"model": "m", "messages": messages})
        self.post({"model": "local-qwen4", "messages": messages})
        colab, local = self.seen
        self.assertEqual(colab["messages"], messages)
        self.assertTrue(masked_indexes(messages, local["messages"]))
        self.assertIn("for local-qwen4", self.log.getvalue())

    def test_tool_definitions_count_towards_the_prompt(self):
        payload = {"model": "m", "messages": tool_loop(33)}
        tools = [{"type": "function", "function": {"name": "f", "description": "d" * 30000}}]
        self.post(payload)
        self.post({**payload, "tools": tools})
        self.assertEqual(self.seen[0]["messages"], payload["messages"])
        self.assertTrue(masked_indexes(payload["messages"], self.seen[1]["messages"]))
        self.assertEqual(self.seen[1]["tools"], tools)

    def test_http_400_is_relayed_and_logged(self):
        self.status, self.reply = 400, b'{"error": "exceeds context"}' + b" " * 300 + b"end"
        with self.assertRaises(urllib.error.HTTPError) as caught:
            self.post({"model": "m", "messages": []})
        with caught.exception as e:
            self.assertEqual((e.code, e.read()), (400, self.reply))
        self.assertIn("exceeds context", self.log.getvalue())
        self.assertEqual(len(self.seen), 1)

    def test_client_disconnect_does_not_fall_back(self):
        gone = threading.Event()

        def stream_until_closed(handler):
            handler.send_response(200)
            handler.end_headers()
            try:
                while not gone.is_set():
                    handler.wfile.write(b"data: x\n\n" * 500)
            except OSError:
                gone.set()

        self.respond = stream_until_closed
        body = b'{"messages": []}'
        with socket.create_connection(self.server.server_address, timeout=5) as client:
            client.sendall(b"POST /v1/chat/completions HTTP/1.1\r\nContent-Length: %d\r\n\r\n%s" % (len(body), body))
            self.assertIn(b"200", client.recv(100))
            client.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        self.assertTrue(gone.wait(5), "the upstream request stays open")
        self.wait_for_log("client disconnected")
        self.assertEqual(self.stderr.getvalue(), "")
        self.assertEqual(len(self.seen), 1)
        self.assertEqual(self.state.colab_down_until, 0)

    def test_backend_breaking_off_mid_stream_closes_the_response(self):
        def break_off(handler):
            handler.wfile.write(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n")

        self.respond = break_off
        with self.assertRaises(http.client.IncompleteRead) as caught:
            self.post({"model": "m", "messages": []})
        self.assertEqual(caught.exception.partial, b"hello")
        self.assertEqual(len(self.seen), 1)


class ColabGlimmerCliTest(unittest.TestCase):
    """The commands of colab-glimmer, with fake colab, ssh and systemd programs that log their arguments."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.active = 0
        test = self

        class Runtime(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                body = json.dumps({"active_requests": test.active}).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        runtime, url = start_mock(Runtime)
        self.addCleanup(runtime.server_close)
        self.addCleanup(runtime.shutdown)
        self.port = url.rsplit(":", 1)[1]
        for name in ("colab", "ssh", "ssh-keygen", "systemctl", "systemd-notify"):
            self.fake(name)

    def fake(self, name, body=""):
        path = self.dir / name
        path.write_text(f'#!{shutil.which("bash")}\necho "{name} $*" >>"{self.dir}/log"\n{body}\n')
        path.chmod(0o755)

    def run_cli(self, *args):
        result = subprocess.run(
            ["bash", "-euo", "pipefail", os.environ["COLAB_GLIMMER_UNDER_TEST"], *args],
            env={
                "PATH": f"{self.dir}:{os.environ['PATH']}",
                "HOME": str(self.dir),
                "XDG_RUNTIME_DIR": str(self.dir),
                "RUNTIME_DIRECTORY": str(self.dir),
                "COLAB_GLIMMER_PORT": self.port,
                "COLAB_GLIMMER_SCRIPT": "glimmer.py",
            },
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
        log = self.dir / "log"
        return result, log.read_text().splitlines() if log.exists() else []

    def test_stop_if_idle_waits_for_a_running_request(self):
        self.active = 1
        result, calls = self.run_cli("stop", "--if-idle")
        self.assertEqual((result.returncode, calls), (0, []))
        self.assertIn("busy", result.stdout)

        self.active = 0
        _, calls = self.run_cli("stop", "--if-idle")
        self.assertEqual(calls, ["systemctl --user stop colab-glimmer.service"])

    def test_the_service_is_ready_once_the_forwarded_server_answers(self):
        self.fake("colab", 'if [[ "$1" == exec ]]; then echo "[1s] loading"; echo READY; fi')
        self.fake("ssh", "sleep 0.2")
        result, calls = self.run_cli("serve")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("systemd-notify --status=[1s] loading", calls)
        self.assertEqual(calls.count("systemd-notify --ready --status=serving"), 1)

    def test_attach_uses_the_only_browser_runtime(self):
        def runtimes(*lines):
            listing = "\n".join(lines)
            self.fake("colab", f"if [[ $1 == sessions ]]; then echo '{listing}'; elif [[ $1 == exec ]]; then echo READY; fi")

        browser = "[?] gpu-l4-browser | Hardware: L4 | Shape: Standard | Variant: GPU"
        other = "[training] gpu-l4-own | Hardware: L4 | Shape: Standard | Variant: GPU"
        for listing in ((other,), (browser, browser.replace("browser", "second"))):
            runtimes(*listing)
            result, calls = self.run_cli("attach")
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn("systemctl --user start colab-glimmer.service", calls)

        runtimes(browser, other)
        result, calls = self.run_cli("attach")
        self.assertEqual((result.returncode, calls[-1]), (0, "systemctl --user start colab-glimmer.service"))

        sessions = self.dir / ".config/colab-cli/sessions.json"
        sessions.parent.mkdir(parents=True)
        sessions.write_text('{"training": {}}')
        self.fake("ssh", "sleep 0.2")
        result, calls = self.run_cli("serve")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(any(call.startswith("colab new") for call in calls))
        stored = json.loads(sessions.read_text())
        self.assertEqual((stored["glimmer"]["endpoint"], stored["training"]), ("gpu-l4-browser", {}))

        # The next start asks for a runtime of its own.
        _, calls = self.run_cli("serve")
        self.assertIn("colab new -s glimmer --gpu L4", calls)

    def test_the_service_fails_when_no_gpu_is_available(self):
        self.fake("colab", "exit 1")
        result, calls = self.run_cli("serve")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("systemd-notify --ready --status=serving", calls)
        self.assertEqual(calls[-1], "colab new -s glimmer --gpu L4")

    def test_the_service_fails_when_the_model_does_not_load(self):
        self.fake("colab", 'if [[ "$1" == exec ]]; then echo "no memory"; exit 1; fi')
        result, calls = self.run_cli("serve")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("systemd-notify --ready --status=serving", calls)


if __name__ == "__main__":
    unittest.main()
