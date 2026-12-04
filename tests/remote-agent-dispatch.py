#!/usr/bin/env python3
"""Unit tests for modules/home-manager/dev/remote-agent-dispatch.py."""
import importlib.util
import io
import json
import os
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from contextlib import redirect_stdout
from http.server import ThreadingHTTPServer
from pathlib import Path


SCRIPT_PATH = Path(__file__).resolve().parent.parent / "modules/home-manager/dev/remote-agent-dispatch.py"
SPEC = importlib.util.spec_from_file_location("remote_agent_dispatch", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MOD)


class RemoteAgentDispatchTests(unittest.TestCase):
    def test_resolve_repo_blocks_traversal_and_non_git(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "sagyo"
            (root / "flake_public" / ".git").mkdir(parents=True)
            (root / "plain_dir").mkdir(parents=True)

            self.assertEqual(MOD.resolve_repo(root, "flake_public"), (root / "flake_public").resolve())
            with self.assertRaises(ValueError):
                MOD.resolve_repo(root, "../etc")
            with self.assertRaises(ValueError):
                MOD.resolve_repo(root, "plain_dir")

    def test_hmac_token_mint_verify_and_expiry(self):
        secret = b"test-secret"
        tok, _ = MOD.mint_hmac_token(secret, ttl_seconds=600, now=1000)
        self.assertTrue(MOD.verify_hmac_token(secret, tok, now=1599))
        self.assertFalse(MOD.verify_hmac_token(secret, tok, now=1601))
        self.assertFalse(MOD.verify_hmac_token(b"wrong-secret", tok, now=1100))
        self.assertFalse(MOD.verify_hmac_token(secret, "bad-token", now=1100))

    def test_http_server_auth_and_dispatch(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            root = tmp_path / "sagyo"
            (root / "demo" / ".git").mkdir(parents=True)
            state = tmp_path / "state"
            env = {
                "REMOTE_AGENT_REPO_ROOT": str(root),
                "REMOTE_AGENT_STATE_DIR": str(state),
            }
            server = ThreadingHTTPServer(("127.0.0.1", 0), MOD.make_http_handler(env))
            port = server.server_address[1]
            t = threading.Thread(target=server.serve_forever, daemon=True)
            t.start()
            try:
                secret = MOD.ensure_hmac_secret(state)
                tok, _ = MOD.mint_hmac_token(secret, ttl_seconds=600)

                # Unauthorized rejected
                req_unauth = urllib.request.Request(
                    f"http://127.0.0.1:{port}/dispatch",
                    data=b'{"argv":["status"]}',
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    urllib.request.urlopen(req_unauth)
                self.assertEqual(ctx.exception.code, 401)

                # Authorized status succeeds
                req_ok = urllib.request.Request(
                    f"http://127.0.0.1:{port}/dispatch",
                    data=b'{"argv":["status"]}',
                    method="POST",
                    headers={
                        "Authorization": f"Bearer {tok}",
                        "Content-Type": "application/json",
                    },
                )
                with urllib.request.urlopen(req_ok) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(data["ok"])
                self.assertEqual(data["repos"], ["demo"])
            finally:
                server.shutdown()
                server.server_close()

    def test_async_job_lifecycle_and_gui_wait_exit_code(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            root = tmp_path / "sagyo"
            (root / "demo" / ".git").mkdir(parents=True)
            state = tmp_path / "state"
            fake_runner = tmp_path / "fake-t3.sh"
            fake_runner.write_text("#!/usr/bin/env bash\necho 'need answer'\nexit 2\n", encoding="utf-8")
            os.chmod(fake_runner, 0o700)

            env = {
                "REMOTE_AGENT_REPO_ROOT": str(root),
                "REMOTE_AGENT_STATE_DIR": str(state),
                "REMOTE_AGENT_T3_RUNNER": str(fake_runner),
            }
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = MOD.dispatch(["t3-run", "demo", "fix bug"], env)
            self.assertEqual(rc, 0)
            job_id = json.loads(buf.getvalue())["job_id"]

            for _ in range(30):
                st = MOD.read_job_status(state, job_id)
                if st["status"] != "running":
                    break
                time.sleep(0.1)
            self.assertEqual(st["status"], "waiting_for_gui_answer")
            self.assertEqual(st["exit_code"], 2)
            self.assertIn("need answer", MOD.read_job_log(state, job_id))

    def test_rejects_unlisted_command(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = MOD.dispatch(["rm", "-rf", "/"], {})
        self.assertEqual(rc, 2)
        self.assertIn("command not allowed", buf.getvalue())


if __name__ == "__main__":
    unittest.main()
