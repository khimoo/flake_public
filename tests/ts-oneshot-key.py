#!/usr/bin/env python3
"""Unit tests for modules/home-manager/dev/ts-oneshot-key.py."""
import importlib.util
import unittest
from pathlib import Path


SCRIPT_PATH = Path(__file__).resolve().parent.parent / "modules/home-manager/dev/ts-oneshot-key.py"
SPEC = importlib.util.spec_from_file_location("ts_oneshot_key", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MOD)


class TsOneshotKeyTests(unittest.TestCase):
    def test_normalize_tag(self):
        self.assertEqual(MOD.normalize_tag("gemini-vm"), "tag:gemini-vm")
        self.assertEqual(MOD.normalize_tag("tag:gemini-vm"), "tag:gemini-vm")
        with self.assertRaises(ValueError):
            MOD.normalize_tag("")
        with self.assertRaises(ValueError):
            MOD.normalize_tag("tag:bad tag")

    def test_build_key_request_enforces_ephemeral_single_use(self):
        req = MOD.build_key_request(["gemini-vm"], 1800, "test-key")
        create = req["capabilities"]["devices"]["create"]
        self.assertFalse(create["reusable"])
        self.assertTrue(create["ephemeral"])
        self.assertTrue(create["preauthorized"])
        self.assertEqual(create["tags"], ["tag:gemini-vm"])
        self.assertEqual(req["expirySeconds"], 1800)

        with self.assertRaises(ValueError):
            MOD.build_key_request([], 1800, "x")
        with self.assertRaises(ValueError):
            MOD.build_key_request(["gemini-vm"], 10, "x")


if __name__ == "__main__":
    unittest.main()
