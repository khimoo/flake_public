import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from ruamel.yaml import YAML

CONFIGURE = Path(__file__).resolve().parents[1] / "plamo_translate" / "configure.py"


class ConfigureTests(unittest.TestCase):
    def activate(self, path):
        return subprocess.run(
            [sys.executable, str(CONFIGURE), str(path)], capture_output=True, text=True
        )

    def test_enables_plugin_and_preserves_settings_comments_and_mode(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "settings.yaml"
            path = Path(directory) / "config.yaml"
            path.symlink_to(target.name)
            target.write_text(
                '# Hermes profile\nmodel: "sample"\n'
                'plugins:\n'
                '  hook_callback_timeout: 120 # seconds\n'
                '  enabled: [other] # existing\n'
                '  disabled: [other-disabled, plamo-translate]\n',
                encoding="utf-8",
            )
            target.chmod(0o640)

            result = self.activate(path)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(path.is_symlink())
            self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o640)
            updated = target.read_text(encoding="utf-8")
            self.assertIn('# Hermes profile\nmodel: "sample"', updated)
            self.assertIn("# seconds", updated)
            self.assertIn("# existing", updated)
            self.assertEqual(YAML(typ="safe").load(updated)["plugins"], {
                "hook_callback_timeout": 0,
                "enabled": ["other", "plamo-translate"],
                "disabled": ["other-disabled"],
            })
            inode = target.stat().st_ino
            result = self.activate(path)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(target.stat().st_ino, inode)
            self.assertEqual(target.read_text(encoding="utf-8"), updated)

    def test_creates_missing_configuration_with_private_mode(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "profile" / "config.yaml"
            result = self.activate(path)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(YAML(typ="safe").load(path), {
                "plugins": {"hook_callback_timeout": 0, "enabled": ["plamo-translate"]},
            })
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)

    def test_rejects_malformed_configuration_without_rewriting_or_echoing_contents(self):
        examples = (
            b"plugins: [synthetic-private-value\n",
            b"plugins: synthetic-private-value\n",
            b"plugins: {enabled: synthetic-private-value}\n",
            b"plugins: {disabled: [42]}\n",
        )
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "config.yaml"
            for initial in examples:
                with self.subTest(initial=initial):
                    path.write_bytes(initial)
                    result = self.activate(path)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("Hermes", result.stderr)
                    self.assertNotIn("synthetic-private-value", result.stderr)
                    self.assertEqual(path.read_bytes(), initial)
                    self.assertEqual(os.listdir(directory), ["config.yaml"])
