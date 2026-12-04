#!/usr/bin/env python3
"""Validate tailscale/policy.hujson syntax and Funnel attribute for tag:remote-agent-host."""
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
    def test_policy_parses_and_enables_funnel(self):
        policy = json.loads(strip_hujson(POLICY_PATH.read_text(encoding="utf-8")))
        self.assertIn("tag:remote-agent-host", policy["tagOwners"])
        node_attrs = policy.get("nodeAttrs", [])
        self.assertTrue(
            any("tag:remote-agent-host" in a.get("target", []) and "funnel" in a.get("attr", []) for a in node_attrs)
        )


if __name__ == "__main__":
    unittest.main()
