#!/usr/bin/env python3
"""Unit tests for modules/home-manager/dev/gh-oneshot-token.py."""
import base64
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPT_PATH = Path(__file__).resolve().parent.parent / "modules/home-manager/dev/gh-oneshot-token.py"
SPEC = importlib.util.spec_from_file_location("gh_oneshot_token", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MOD)


class GhOneshotTokenTests(unittest.TestCase):
    def test_normalize_repo_name(self):
        self.assertEqual(MOD.normalize_repo_name("flake_public"), "flake_public")
        self.assertEqual(MOD.normalize_repo_name("khimoo/flake_public"), "flake_public")
        self.assertEqual(MOD.normalize_repo_name("khimoo/flake_public.git"), "flake_public")
        with self.assertRaises(ValueError):
            MOD.normalize_repo_name("")
        with self.assertRaises(ValueError):
            MOD.normalize_repo_name("a/b/c")

    def test_build_request_body_default_and_readonly(self):
        rw = MOD.build_request_body(["khimoo/flake_public", "agents-private"], readonly=False)
        self.assertEqual(rw["repositories"], ["flake_public", "agents-private"])
        self.assertEqual(rw["permissions"], {"contents": "write", "pull_requests": "write", "actions": "read"})
        self.assertNotIn("workflows", rw["permissions"])

        ro = MOD.build_request_body(["agents-private"], readonly=True)
        self.assertEqual(ro["repositories"], ["agents-private"])
        self.assertEqual(ro["permissions"], {"contents": "read"})

        with self.assertRaises(ValueError):
            MOD.build_request_body([])

    def test_parse_args_requires_repo(self):
        with self.assertRaises(SystemExit) as ctx:
            MOD.parse_args([])
        self.assertNotEqual(ctx.exception.code, 0)

        ns = MOD.parse_args(["--ro", "--raw", "flake_public"])
        self.assertEqual(ns.repos, ["flake_public"])
        self.assertTrue(ns.ro)
        self.assertTrue(ns.raw)

    def test_make_jwt_signs_and_verifies_with_openssl(self):
        with tempfile.TemporaryDirectory() as tmp:
            priv = Path(tmp) / "priv.pem"
            pub = Path(tmp) / "pub.pem"
            subprocess.check_call(
                ["openssl", "genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048", "-out", str(priv)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            subprocess.check_call(
                ["openssl", "rsa", "-in", str(priv), "-pubout", "-out", str(pub)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            token = MOD.make_jwt("123456", str(priv), now=1700000000)
            parts = token.split(".")
            self.assertEqual(len(parts), 3)

            def decode_seg(seg: str) -> bytes:
                pad = "=" * (-len(seg) % 4)
                return base64.urlsafe_b64decode(seg + pad)

            header = json.loads(decode_seg(parts[0]))
            payload = json.loads(decode_seg(parts[1]))
            self.assertEqual(header, {"alg": "RS256", "typ": "JWT"})
            self.assertEqual(payload, {"iat": 1699999940, "exp": 1700000540, "iss": "123456"})

            sig_file = Path(tmp) / "sig.bin"
            sig_file.write_bytes(decode_seg(parts[2]))
            signing_input = f"{parts[0]}.{parts[1]}".encode("ascii")
            proc = subprocess.run(
                ["openssl", "dgst", "-sha256", "-verify", str(pub), "-signature", str(sig_file)],
                input=signing_input,
                capture_output=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr.decode("utf-8", errors="replace"))


if __name__ == "__main__":
    unittest.main()
