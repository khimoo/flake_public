#!/usr/bin/env python3
"""Unit tests for modules/home-manager/dev/remote-agent-dispatch.py."""
import importlib.util
import io
import json
import os
import tempfile
import time
import unittest
from contextlib import redirect_stdout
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
