#!/usr/bin/env python3
"""Unit tests for modules/home-manager/dev/remote-agent-dispatch.py."""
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


SCRIPT_PATH = Path(os.environ.get("DISPATCH_UNDER_TEST", Path(__file__).resolve().parent.parent /
                                  "modules/home-manager/dev/remote-agent-dispatch.py"))
SPEC = importlib.util.spec_from_file_location("remote_agent_dispatch", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MOD)


class RepositoryCommandTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.repo = self.root / "demo"
        subprocess.run(["git", "init", "-q", str(self.repo)], check=True)
        (self.repo / "file").write_text("one\ntwo\n")
        (self.root / "outside").write_text("private")
        (self.repo / "escape").symlink_to(self.root)

    def dispatch(self, cmd, *args):
        out = io.StringIO()
        code = MOD.dispatch([cmd, "demo", *args], {
            "REMOTE_AGENT_REPO_ROOT": str(self.root), "PATH": os.environ["PATH"],
        }, out)
        return code, json.loads(out.getvalue())

    def test_read_line_range_and_reject_unsafe_paths(self):
        self.assertEqual(self.dispatch("read-file", "file", "2", "2"),
                         (0, {"start_line": 2, "end_line": 2, "content": "two\n"}))
        for path in ("../outside", "escape/outside", ".git/config", "/etc/passwd"):
            with self.subTest(path=path):
                self.assertEqual(self.dispatch("read-file", path)[0], 1)
        self.assertEqual(self.dispatch("read-file", "file", "2", "1")[0], 1)
        (self.repo / "file").write_bytes(b"x" * (256 * 1024 + 1))
        self.assertEqual(self.dispatch("read-file", "file")[0], 1)

    def test_reject_forbidden_commands(self):
        for args in (("sudo", "true"), ("pkexec", "true"), ("nixos-rebuild",),
                     ("rm", "-rf", "."), ("git", "push"), ("git", "remote", "add", "x", "url"),
                     ("git", "-c", "alias.status=!sh", "status"), ("bash", "-c", "true"),
                     ("nix", "run", ".")):
            with self.subTest(args=args):
                code, response = self.dispatch("run-cmd", *args)
                self.assertEqual(code, 1)
                self.assertIn("error", response)

    def test_apply_valid_patch_and_reject_unsafe_or_broken_patch(self):
        patch_text = "--- a/file\n+++ b/file\n@@ -1,2 +1,2 @@\n-one\n+changed\n two\n"
        code, response = self.dispatch("apply-patch", patch_text)
        self.assertEqual(code, 0, response)
        self.assertEqual((self.repo / "file").read_text(), "changed\ntwo\n")
        for path in ("../outside", "escape/outside"):
            with self.subTest(path=path):
                patch_text = f"--- a/{path}\n+++ b/{path}\n@@ -1 +1 @@\n-private\n+changed\n"
                self.assertEqual(self.dispatch("apply-patch", patch_text)[0], 1)
        metadata_patch = "--- /dev/null\n+++ b/.git/secret\n@@ -0,0 +1 @@\n+changed\n"
        self.assertEqual(self.dispatch("apply-patch", metadata_patch)[0], 1)
        self.assertFalse((self.repo / ".git" / "secret").exists())
        self.assertEqual(self.dispatch("apply-patch", "broken")[0], 1)
        self.assertEqual((self.root / "outside").read_text(), "private")
        self.assertEqual((self.repo / "file").read_text(), "changed\ntwo\n")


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
                "CLAUDE_CONFIG_DIR": str(tmp_path),
                "PATH": str(tmp_path),  # 実機の認証状態・CLI を使わない。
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
                self.assertEqual(set(data["quotas"]), {"claude", "codex", "agy"})
                for quota in data["quotas"].values():
                    self.assertEqual(quota["note"], "quota source is missing")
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

    def test_t3_run_forwards_options_and_prompt_as_distinct_arguments(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            repo = tmp_path / "repo root" / "demo"
            (repo / ".git").mkdir(parents=True)
            state = tmp_path / "state"
            fake_runner = tmp_path / "fake t3.sh"
            fake_runner.write_text("printf '%s\\0' \"$@\"\n", encoding="utf-8")
            env = {
                "REMOTE_AGENT_REPO_ROOT": str(repo.parent),
                "REMOTE_AGENT_STATE_DIR": str(state),
                "REMOTE_AGENT_T3_RUNNER": str(fake_runner),
            }
            options = ["--provider", "codex", "--model", "gpt-6.2-sol"]
            prompt = "--model literal; $(printf not-expanded)\n'quoted'"
            for flags, expected in ((options, options), (["--preset", "sol", "--"], options), ([], [])):
                with self.subTest(flags=flags):
                    out = io.StringIO()
                    self.assertEqual(MOD.dispatch(["t3-run", *flags, "demo", prompt], env, out), 0)
                    job_id = json.loads(out.getvalue())["job_id"]
                    for _ in range(30):
                        status = MOD.read_job_status(state, job_id)["status"]
                        if status != "running":
                            break
                        time.sleep(0.1)
                    self.assertEqual(status, "completed")
                    self.assertEqual(MOD.read_job_log(state, job_id).split("\0"),
                                     [*expected, str(repo), prompt, ""])

    def test_t3_run_rejects_invalid_options_before_starting_a_job(self):
        invalid_calls = (
            (["--unknown", "demo", "task"], "unknown t3-run option"),
            (["--provider"], "--provider requires a value"),
            (["--model", "--", "demo", "task"], "--model requires a value"),
            (["--model", "", "demo", "task"], "--model requires a value"),
            (["--preset", "unknown", "demo", "task"], "unknown t3-run preset"),
            (["--preset", "sol", "--model", "manual", "demo", "task"], "cannot be combined"),
            (["--model", "manual", "demo"], "usage: t3-run"),
            (["--model", "a\0b", "demo", "task"], "cannot contain NUL"),
        )
        for args, error in invalid_calls:
            with self.subTest(args=args), patch.object(MOD, "spawn_async_job") as spawn:
                out = io.StringIO()
                self.assertEqual(MOD.dispatch(["t3-run", *args], {}, out), 1)
                self.assertIn(error, json.loads(out.getvalue())["error"])
                spawn.assert_not_called()


class QuotaTests(unittest.TestCase):
    def test_claude_cache_uses_account_windows_and_checks_age(self):
        now = 1767225600  # 2026-01-01T00:00:00Z
        cache = {"accountUuid": "fixture", "fetchedAtMs": (now - 10) * 1000, "utilization": {
            "five_hour": {"utilization": 0, "resets_at": "2026-01-01T11:00:00+09:00"},
            "seven_day": {"utilization": 42, "resets_at": "2026-01-08T00:00:00Z"},
            "seven_day_opus": {"utilization": 100},
        }}
        config = {"oauthAccount": {"accountUuid": "fixture"}, "cachedUsageUtilization": cache}
        windows, note = MOD.parse_claude_quota(config, now)
        self.assertIsNone(note)
        self.assertEqual(windows, {
            "5h": {"used_pct": 0, "reset_at": "2026-01-01T02:00:00+00:00"},
            "weekly": {"used_pct": 42, "reset_at": "2026-01-08T00:00:00+00:00"},
        })
        cache["utilization"]["five_hour"]["resets_at"] = "2025-12-31T23:00:00Z"
        windows, note = MOD.parse_claude_quota(config, now)
        self.assertEqual(set(windows), {"weekly"})
        self.assertIn("expired", note)
        self.assertEqual(MOD.parse_claude_quota(config, now + 3600)[0], {})
        config["oauthAccount"]["accountUuid"] = "other"
        self.assertEqual(MOD.parse_claude_quota(config, now)[0], {})

    def test_codex_classifies_by_window_length_in_account_bucket(self):
        account = {"limitId": "codex", "primary": {
            "windowDurationMins": 10080, "usedPercent": 9, "resetsAt": 1767225600,
        }, "secondary": {"windowDurationMins": 300, "usedPercent": False, "resetsAt": None}}
        expected = {"weekly": {"used_pct": 9, "reset_at": "2026-01-01T00:00:00+00:00"},
                    "5h": {"used_pct": None, "reset_at": None}}
        self.assertEqual(MOD.parse_codex_quota({"rateLimitsByLimitId": {"codex": account}}), expected)
        self.assertEqual(MOD.parse_codex_quota({"rateLimits": account}), expected)
        self.assertEqual(MOD.parse_codex_quota({"rateLimits": {**account, "limitId": "other"}}), {})

    def test_agy_uses_gemini_buckets_and_requires_builtin_result(self):
        report = {"status": "SUCCESS", "num_turns": 0, "command": {"name": "usage", "data": {"groups": [
            {"buckets": [{"id": "3p-weekly", "window": "weekly", "remaining_fraction": 1.0}]},
            {"buckets": [{"id": "gemini-5h", "window": "5h", "remaining_fraction": 0.875,
                          "reset_time": "2026-01-01T00:00:00Z"},
                         {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": -1,
                          "reset_time": "1970-01-01T00:00:00Z"}]},
        ]}}}
        windows, note = MOD.parse_agy_quota(report)
        self.assertIsNone(note)
        self.assertEqual(windows, {"5h": {"used_pct": 12.5, "reset_at": "2026-01-01T00:00:00+00:00"},
                                   "weekly": {"used_pct": None, "reset_at": None}})
        self.assertEqual(MOD.parse_agy_quota({**report, "num_turns": 1})[0], {})

    def test_status_and_quota_survive_failures_without_leaking_output(self):
        with (
            patch.object(MOD, "read_claude_quota", side_effect=ValueError("fixture-sensitive")),
            patch.object(MOD, "read_codex_quota", return_value=({"5h": MOD.quota_window(16)}, None)),
            patch.object(MOD.subprocess, "run", side_effect=subprocess.TimeoutExpired("agy", 1, b"fixture-sensitive")),
            patch.object(MOD, "t3_server_healthy", return_value=False),
        ):
            for command in ("status", "quota"):
                out = io.StringIO()
                self.assertEqual(MOD.dispatch([command], {}, out), 0)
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
            with patch.object(MOD, "CODEX_QUOTA_TIMEOUT", 0.1):
                with self.assertRaises(TimeoutError):
                    MOD.read_codex_quota({"PATH": tmp})


if __name__ == "__main__":
    unittest.main()
