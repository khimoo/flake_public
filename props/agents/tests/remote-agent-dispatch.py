#!/usr/bin/env python3
"""Unit tests for remote-agent-dispatch.py and agent-quota.py."""
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from contextlib import redirect_stdout
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch


HERE = Path(__file__).resolve().parent.parent
DISPATCH_PATH = Path(os.environ.get("DISPATCH_UNDER_TEST", HERE / "remote-agent-dispatch.py"))
QUOTA_PATH = Path(os.environ.get("QUOTA_UNDER_TEST", HERE / "agent-quota.py"))


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


MOD = load_module("remote_agent_dispatch", DISPATCH_PATH)
QUOTA_MOD = load_module("agent_quota", QUOTA_PATH)


class GenericCommandTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.state = self.root / "state"
        self.repo = self.root / "demo"
        self.repo.mkdir()
        (self.repo / "file").write_text("one\ntwo\n")
        (self.root / "outside").write_text("private")

    def dispatch(self, *argv):
        out = io.StringIO()
        code = MOD.dispatch(list(argv), {
            "REMOTE_AGENT_REPO_ROOT": str(self.root),
            "REMOTE_AGENT_STATE_DIR": str(self.state),
            "PATH": os.environ["PATH"],
        }, out)
        return code, json.loads(out.getvalue())

    def test_exec_and_sh_support_cwd_timeout_and_truncation(self):
        code, response = self.dispatch("exec", "--cwd", "demo", "pwd")
        self.assertEqual(code, 0, response)
        self.assertEqual(response["output"].strip(), str(self.repo.resolve()))
        self.assertFalse(response["truncated"])

        code, response = self.dispatch("sh", "--cwd", str(self.root), "cat outside && echo ok")
        self.assertEqual(code, 0, response)
        self.assertEqual(response["output"], "privateok\n")

        with patch.object(MOD, "OUTPUT_LIMIT", 64):
            code, response = self.dispatch(
                "exec", "--cwd", "demo", sys.executable, "-c", "print('a' * 500)",
            )
            self.assertTrue(response["truncated"])
            self.assertEqual(len(response["output"]), 64)

        code, response = self.dispatch("exec", "--timeout", "9999", "true")
        self.assertEqual(code, 1)
        self.assertIn("--timeout", response["error"])

    def test_exec_and_sh_detach_spawns_background_job_with_log_and_exit_code(self):
        code, response = self.dispatch("sh", "--cwd", "demo", "--detach", "echo detached-ok && exit 0")
        self.assertEqual(code, 0, response)
        log_path = Path(response["log_path"])
        exit_path = Path(response["exit_code_path"])

        for _ in range(30):
            if exit_path.is_file():
                break
            time.sleep(0.1)
        self.assertTrue(exit_path.is_file())
        self.assertEqual(exit_path.read_text(encoding="utf-8").strip(), "0")
        self.assertIn("detached-ok", log_path.read_text(encoding="utf-8"))

    def test_read_file_write_file_and_hmac_key_protection(self):
        nested = self.root / "notes" / "hello.txt"
        code, response = self.dispatch("write-file", str(nested), "line1\nline2\nline3\n")
        self.assertEqual(code, 0, response)
        self.assertEqual(nested.read_text(), "line1\nline2\nline3\n")

        code, response = self.dispatch("read-file", str(nested), "2", "3")
        self.assertEqual(code, 0, response)
        self.assertEqual(response["start_line"], 2)
        self.assertEqual(response["end_line"], 3)
        self.assertEqual(response["total_lines"], 3)
        self.assertFalse(response["truncated"])
        self.assertEqual(response["content"], "line2\nline3\n")

        code, response = self.dispatch("read-file", "demo/file", "2", "2")
        self.assertEqual(code, 0, response)
        self.assertEqual(response["content"], "two\n")

        self.assertEqual(self.dispatch("read-file", "demo/file", "2", "1")[0], 1)

        MOD.ensure_hmac_secret(self.state)
        hmac_path = str(self.state / "hmac.key")
        self.assertEqual(self.dispatch("read-file", hmac_path)[0], 1)
        self.assertEqual(self.dispatch("write-file", hmac_path, "overwrite")[0], 1)

        audit_lines = (self.state / "audit.jsonl").read_text(encoding="utf-8").splitlines()
        self.assertTrue(audit_lines)
        self.assertNotIn("line1\nline2", "\n".join(audit_lines))


class RemoteAgentDispatchTests(unittest.TestCase):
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
            (root / "demo").mkdir(parents=True)
            state = tmp_path / "state"
            env = {
                "REMOTE_AGENT_REPO_ROOT": str(root),
                "REMOTE_AGENT_STATE_DIR": str(state),
                "PATH": os.environ["PATH"],
            }
            server = ThreadingHTTPServer(("127.0.0.1", 0), MOD.make_http_handler(env))
            port = server.server_address[1]
            t = threading.Thread(target=server.serve_forever, daemon=True)
            t.start()
            try:
                secret = MOD.ensure_hmac_secret(state)
                tok, _ = MOD.mint_hmac_token(secret, ttl_seconds=600)

                req_unauth = urllib.request.Request(
                    f"http://127.0.0.1:{port}/dispatch",
                    data=b'{"argv":["exec","echo","hi"]}',
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    urllib.request.urlopen(req_unauth)
                self.assertEqual(ctx.exception.code, 401)

                req_ok = urllib.request.Request(
                    f"http://127.0.0.1:{port}/dispatch",
                    data=b'{"argv":["exec","--cwd","demo","echo","hi"]}',
                    method="POST",
                    headers={
                        "Authorization": f"Bearer {tok}",
                        "Content-Type": "application/json",
                    },
                )
                with urllib.request.urlopen(req_ok) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(data["exit_code"], 0)
                self.assertEqual(data["output"], "hi\n")
            finally:
                server.shutdown()
                server.server_close()

    def test_session_key_lives_only_as_long_as_its_tokens(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            first, exp = MOD.open_session(state, 60, now=1000)
            key = (state / "hmac.key").read_bytes().strip()
            second, _ = MOD.open_session(state, 600, now=1030)
            self.assertTrue(MOD.verify_hmac_token(key, first, now=exp))
            self.assertTrue(MOD.verify_hmac_token(key, second, now=1500))

            self.assertFalse(MOD.close_expired_session(state, now=exp + 1), "the longer token is still valid")
            self.assertTrue((state / "hmac.key").exists())
            self.assertTrue(MOD.close_expired_session(state, now=1631))
            self.assertFalse((state / "hmac.key").exists())

            MOD.open_session(state, 60, now=2000)
            new_key = (state / "hmac.key").read_bytes().strip()
            stolen, _ = MOD.mint_hmac_token(key, 86400, now=1500)
            self.assertFalse(MOD.verify_hmac_token(new_key, stolen, now=2000))

    def test_an_expired_key_is_replaced_even_if_the_server_never_closed_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            MOD.open_session(state, 60, now=1000)
            old = (state / "hmac.key").read_bytes()
            MOD.open_session(state, 60, now=5000)
            self.assertNotEqual(old, (state / "hmac.key").read_bytes())

    def test_server_refuses_to_listen_without_a_token_and_stops_after_the_last_one(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            env = {"REMOTE_AGENT_STATE_DIR": tmp}
            (state / "hmac.key").write_text("left over\n")
            self.assertEqual(MOD.run_server("127.0.0.1:0", env), 0)
            self.assertFalse((state / "hmac.key").exists())

            MOD.open_session(state, 60)
            server = threading.Thread(target=MOD.run_server, args=("127.0.0.1:0", env, 0.05), daemon=True)
            server.start()
            server.join(0.5)
            self.assertTrue(server.is_alive())
            (state / "deadline").write_text("1\n")
            server.join(5)
            self.assertFalse(server.is_alive())
            self.assertFalse((state / "hmac.key").exists())

    def test_rejects_unlisted_command(self):
        buf = io.StringIO()
        # Without a state directory of its own, this would be logged in the user's real audit log.
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(buf):
            rc = MOD.dispatch(["rm", "-rf", "/"], {"REMOTE_AGENT_STATE_DIR": tmp})
        self.assertEqual(rc, 2)
        self.assertIn("command not allowed", buf.getvalue())


class QuotaTests(unittest.TestCase):
    def test_claude_cache_uses_account_windows_and_checks_age(self):
        now = 1767225600  # 2026-01-01T00:00:00Z
        cache = {"accountUuid": "fixture", "fetchedAtMs": (now - 10) * 1000, "utilization": {
            "five_hour": {"utilization": 0, "resets_at": "2026-01-01T11:00:00+09:00"},
            "seven_day": {"utilization": 42, "resets_at": "2026-01-08T00:00:00Z"},
            "seven_day_opus": {"utilization": 100},
        }}
        config = {"oauthAccount": {"accountUuid": "fixture"}, "cachedUsageUtilization": cache}
        windows, note = QUOTA_MOD.parse_claude_quota(config, now)
        self.assertIsNone(note)
        self.assertEqual(windows, {
            "5h": {"used_pct": 0, "reset_at": "2026-01-01T02:00:00+00:00"},
            "weekly": {"used_pct": 42, "reset_at": "2026-01-08T00:00:00+00:00"},
        })
        cache["utilization"]["five_hour"]["resets_at"] = "2025-12-31T23:00:00Z"
        windows, note = QUOTA_MOD.parse_claude_quota(config, now)
        self.assertEqual(set(windows), {"weekly"})
        self.assertIn("expired", note)
        self.assertEqual(QUOTA_MOD.parse_claude_quota(config, now + 3600)[0], {})
        config["oauthAccount"]["accountUuid"] = "other"
        self.assertEqual(QUOTA_MOD.parse_claude_quota(config, now)[0], {})

    def test_codex_classifies_by_window_length_in_account_bucket(self):
        account = {"limitId": "codex", "primary": {
            "windowDurationMins": 10080, "usedPercent": 9, "resetsAt": 1767225600,
        }, "secondary": {"windowDurationMins": 300, "usedPercent": False, "resetsAt": None}}
        expected = {"weekly": {"used_pct": 9, "reset_at": "2026-01-01T00:00:00+00:00"},
                    "5h": {"used_pct": None, "reset_at": None}}
        self.assertEqual(QUOTA_MOD.parse_codex_quota({"rateLimitsByLimitId": {"codex": account}}), expected)
        self.assertEqual(QUOTA_MOD.parse_codex_quota({"rateLimits": account}), expected)
        self.assertEqual(QUOTA_MOD.parse_codex_quota({"rateLimits": {**account, "limitId": "other"}}), {})

    def test_agy_uses_gemini_buckets_and_requires_builtin_result(self):
        report = {"status": "SUCCESS", "num_turns": 0, "command": {"name": "usage", "data": {"groups": [
            {"buckets": [{"id": "3p-weekly", "window": "weekly", "remaining_fraction": 1.0}]},
            {"buckets": [{"id": "gemini-5h", "window": "5h", "remaining_fraction": 0.875,
                          "reset_time": "2026-01-01T00:00:00Z"},
                         {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": -1,
                          "reset_time": "1970-01-01T00:00:00Z"}]},
        ]}}}
        windows, note = QUOTA_MOD.parse_agy_quota(report)
        self.assertIsNone(note)
        self.assertEqual(windows, {"5h": {"used_pct": 12.5, "reset_at": "2026-01-01T00:00:00+00:00"},
                                   "weekly": {"used_pct": None, "reset_at": None}})
        self.assertEqual(QUOTA_MOD.parse_agy_quota({**report, "num_turns": 1})[0], {})

    def test_collect_quotas_survives_failures_without_leaking_output(self):
        with (
            patch.object(QUOTA_MOD, "read_claude_quota", side_effect=ValueError("fixture-sensitive")),
            patch.object(QUOTA_MOD, "read_codex_quota", return_value=({"5h": QUOTA_MOD.quota_window(16)}, None)),
            patch.object(QUOTA_MOD.subprocess, "run", side_effect=subprocess.TimeoutExpired("agy", 1, b"fixture-sensitive")),
        ):
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(QUOTA_MOD.main(), 0)
            self.assertNotIn("fixture-sensitive", out.getvalue())
            data = json.loads(out.getvalue())
            self.assertTrue(data["ok"])
            quotas = data["quotas"]
            self.assertEqual(quotas["claude"]["note"], "quota check failed")
            self.assertEqual(quotas["agy"]["note"], "quota check timed out")
            self.assertEqual(quotas["agy"]["weekly"], {"used_pct": None, "reset_at": None})
            self.assertEqual(quotas["codex"]["5h"]["used_pct"], 16)

    def test_codex_stdio_requires_reply_within_deadline(self):
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / "codex"
            program.write_text(f"#!{sys.executable}\nimport sys, time\n"
                               "sys.stdin.readline()\nsys.stdout.write('{')\nsys.stdout.flush()\n"
                               "time.sleep(20)\n", encoding="utf-8")
            program.chmod(0o700)
            with patch.object(QUOTA_MOD, "CODEX_QUOTA_TIMEOUT", 0.1):
                with self.assertRaises(TimeoutError):
                    QUOTA_MOD.read_codex_quota({"PATH": tmp})


if __name__ == "__main__":
    unittest.main()
