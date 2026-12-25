import json
import os
import pwd
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

# Stands in for systemctl and hermes. The files in $FAKE decide what they answer.
FAKE = """#!{python}
import json, os, sys
from pathlib import Path
fake = Path({fake!r})
if "send" in sys.argv:
    if (fake / "offline").exists():
        sys.exit(1)
    with (fake / "sent").open("a") as f:
        f.write(json.dumps(sys.stdin.read()) + "\\n")
elif "start" in sys.argv:
    if (fake / "report").exists():
        Path({state!r}, "report").write_text((fake / "report").read_text())
    sys.exit(1)
elif "--user" in sys.argv:
    print("[]")
else:
    print(json.dumps([{{"unit": u, "description": u}} for u in (fake / "failed").read_text().split()]))
"""


class WatchTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.fake = Path(tmp.name) / "fake"
        self.state = Path(tmp.name) / "state"
        (self.fake / "bin").mkdir(parents=True)
        (self.fake / "backup.zip").touch()
        for name in ("systemctl", "hermes"):
            tool = self.fake / "bin" / name
            tool.write_text(FAKE.format(python=sys.executable, fake=str(self.fake), state=str(self.state)))
            tool.chmod(0o755)

    def watch(self, *failed):
        (self.fake / "failed").write_text(" ".join(failed))
        env = {
            "PATH": str(self.fake / "bin"),
            "WATCH_STATE": str(self.state),
            "WATCH_USER": pwd.getpwuid(os.getuid()).pw_name,
            "WATCH_INVESTIGATE_UNIT": "investigate.service",
            "WATCH_HEALTH_URL": self.fake.as_uri(),
            "WATCH_HEALTH_WAIT_S": "0",
            "WATCH_BACKUP_DIR": str(self.fake),
        }
        result = subprocess.run([sys.executable, os.environ["WATCH_UNDER_TEST"]], env=env, capture_output=True, text=True)
        self.assertNotIn("Traceback", result.stderr)
        return result.returncode

    def sent(self):
        path = self.fake / "sent"
        messages = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
        path.unlink(missing_ok=True)
        return messages

    def test_each_problem_is_reported_once_until_it_comes_back(self):
        self.assertEqual(self.watch("a.service"), 0)
        self.assertIn("a.service", "".join(self.sent()))
        self.watch("a.service")
        self.assertEqual(self.sent(), [])
        self.watch("a.service", "b.service")
        (message,) = self.sent()
        self.assertIn("b.service", message)
        self.assertNotIn("a.service", message)
        self.watch()
        self.watch("a.service")
        self.assertEqual(len(self.sent()), 1)

    def test_a_problem_is_kept_until_the_phone_can_be_reached(self):
        (self.fake / "offline").touch()
        self.assertEqual(self.watch("a.service"), 1)
        (self.fake / "offline").unlink()
        self.assertEqual(self.watch(), 0)
        self.assertIn("a.service", "".join(self.sent()))
        self.watch()
        self.assertEqual(self.sent(), [])

    def test_a_report_is_added_only_to_the_problem_it_was_written_for(self):
        (self.fake / "report").write_text("the cause")
        self.watch("a.service")
        self.assertIn("the cause", "".join(self.sent()))
        (self.fake / "report").unlink()
        self.watch("a.service", "b.service")
        (message,) = self.sent()
        self.assertNotIn("the cause", message)


if __name__ == "__main__":
    unittest.main()
