#!/usr/bin/env python3
"""Validate tailscale/policy.hujson syntax and least-privilege constraints for tag:gemini-vm."""
import json
import re
import unittest
from pathlib import Path


POLICY_PATH = Path(__file__).resolve().parent.parent / "tailscale/policy.hujson"


def strip_hujson(text: str) -> str:
    out = []
    i = 0
    in_str = False
    escape = False
    n = len(text)
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_str = False
            i += 1
        else:
            if ch == '"':
                in_str = True
                out.append(ch)
                i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            else:
                out.append(ch)
                i += 1
    cleaned = "".join(out)
    return re.sub(r",(\s*[}\]])", r"\1", cleaned)


class TailscalePolicyTests(unittest.TestCase):
    def test_policy_parses_and_restricts_gemini_vm(self):
        policy = json.loads(strip_hujson(POLICY_PATH.read_text(encoding="utf-8")))
        self.assertIn("tag:gemini-vm", policy["tagOwners"])
        self.assertIn("tag:remote-agent-host", policy["tagOwners"])

        gemini_rules = [r for r in policy["acls"] if "tag:gemini-vm" in r.get("src", [])]
        self.assertEqual(len(gemini_rules), 1)
        self.assertEqual(gemini_rules[0]["action"], "accept")
        self.assertEqual(gemini_rules[0]["dst"], ["tag:remote-agent-host:22"])

        gemini_tests = [t for t in policy.get("tests", []) if t.get("src") == "tag:gemini-vm"]
        self.assertTrue(gemini_tests)
        self.assertIn("tag:remote-agent-host:22", gemini_tests[0]["accept"])
        self.assertIn("tag:remote-agent-host:8780", gemini_tests[0]["deny"])


if __name__ == "__main__":
    unittest.main()
