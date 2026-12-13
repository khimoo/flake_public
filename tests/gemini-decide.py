#!/usr/bin/env python3
"""Unit tests for modules/home-manager/dev/gemini-decide.py."""

import base64
import importlib.util
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path


SCRIPT_PATH = Path(
    os.environ.get(
        "GEMINI_DECIDE_UNDER_TEST",
        str(Path(__file__).resolve().parent.parent / "modules/home-manager/dev/gemini-decide.py"),
    )
)
SPEC = importlib.util.spec_from_file_location("gemini_decide", SCRIPT_PATH)
assert SPEC and SPEC.loader
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


class GeminiDecideTests(unittest.TestCase):
    def run_cli(self, argv, *, stdin_text="", is_tty=True, env=None, caller=None):
        stdout = io.StringIO()
        stderr = io.StringIO()
        with redirect_stdout(stdout), redirect_stderr(stderr):
            code = MOD.main(
                argv,
                stdin_stream=io.StringIO(stdin_text),
                stdin_is_tty=is_tty,
                environ={} if env is None else env,
                caller=caller,
            )
        return code, stdout.getvalue(), stderr.getvalue()

    def test_yesno_dry_run_from_stdin(self):
        code, out, err = self.run_cli(
            [
                "yesno",
                "Did the item arrive damaged?",
                "--true-desc",
                "Physically broken.",
                "--false-desc",
                "Not broken.",
                "--dry-run",
            ],
            stdin_text="The blue mug arrived cracked.",
            is_tty=False,
        )
        self.assertEqual(code, 0, err)
        payload = json.loads(out)
        self.assertEqual(payload["model"], "gemini-decision-1")
        self.assertEqual(payload["input"], "The blue mug arrived cracked.")
        self.assertEqual(
            payload["questions"],
            {
                "answer": {
                    "type": "noul",
                    "instructions": "Did the item arrive damaged?",
                    "criteria": {
                        "true_description": "Physically broken.",
                        "false_description": "Not broken.",
                    },
                }
            },
        )

    def test_choice_options_and_raw_output(self):
        captured = {}

        def fake_call(payload, api_key, *, endpoint, timeout):
            captured["payload"] = payload
            captured["api_key"] = api_key
            captured["endpoint"] = endpoint
            return {
                "answers": {
                    "route": {
                        "type": "choice",
                        "choice": "billing",
                        "probabilities": {"billing": 0.96, "tech": 0.04},
                        "confidence": 0.96,
                    }
                }
            }

        code, out, err = self.run_cli(
            [
                "choice",
                "Route this ticket.",
                "--id",
                "route",
                "--option",
                "billing=Refunds and invoices",
                "--option",
                "tech",
                "--text",
                "Charged twice",
                "--raw",
            ],
            env={"GEMINI_API_KEY": "test-secret"},
            caller=fake_call,
        )
        self.assertEqual(code, 0, err)
        self.assertEqual(out.strip(), "billing")
        self.assertEqual(captured["api_key"], "test-secret")
        self.assertEqual(
            captured["payload"]["questions"]["route"]["criteria"],
            {"billing": "Refunds and invoices", "tech": ""},
        )

    def test_score_dry_run_and_validation(self):
        code, out, err = self.run_cli(
            [
                "score",
                "Rate urgency.",
                "--level",
                "Low",
                "--level",
                "Medium",
                "--level",
                "High",
                "--text",
                "Site down",
                "--dry-run",
            ]
        )
        self.assertEqual(code, 0, err)
        payload = json.loads(out)
        self.assertEqual(payload["questions"]["answer"]["type"], "score")
        self.assertEqual(payload["questions"]["answer"]["criteria"], ["Low", "Medium", "High"])

        code, _, err = self.run_cli(
            ["score", "Rate urgency.", "--level", "Only one", "--text", "x", "--dry-run"]
        )
        self.assertEqual(code, 2)
        self.assertIn("at least 2", err)

    def test_yesno_check_threshold(self):
        def fake_call(payload, api_key, *, endpoint, timeout):
            return {"answers": {"answer": {"type": "noul", "noul": 0.42, "confidence": 0.58}}}

        code, out, err = self.run_cli(
            ["yesno", "Urgent?", "--text", "Later is fine", "--check-threshold", "0.7", "--raw"],
            env={"GEMINI_API_KEY": "k"},
            caller=fake_call,
        )
        self.assertEqual(code, 1, err)
        self.assertEqual(out.strip(), "0.42")

        code, out, err = self.run_cli(
            ["yesno", "Urgent?", "--text", "Later is fine", "--check-threshold", "0.4"],
            env={"GEMINI_API_KEY": "k"},
            caller=fake_call,
        )
        self.assertEqual(code, 0, err)
        self.assertAlmostEqual(json.loads(out)["answers"]["answer"]["noul"], 0.42)

    def test_multimodal_pdf_and_image_and_uri(self):
        with tempfile.TemporaryDirectory() as tmp:
            pdf = Path(tmp) / "doc.pdf"
            pdf.write_bytes(b"%PDF-1.4\nhello")
            png = Path(tmp) / "img.png"
            png.write_bytes(b"\x89PNG\r\n\x1a\n")
            txt = Path(tmp) / "note.md"
            txt.write_text("# Note\nhello", encoding="utf-8")

            code, out, err = self.run_cli(
                [
                    "yesno",
                    "Has invoice?",
                    "--text",
                    "Header",
                    "--file",
                    str(txt),
                    "--file",
                    str(pdf),
                    "--file",
                    str(png),
                    "--uri",
                    "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
                    "--resolution",
                    "low",
                    "--pages",
                    "1-3",
                    "--dry-run",
                ]
            )
            self.assertEqual(code, 0, err)
            blocks = json.loads(out)["input"]
            self.assertEqual([b["type"] for b in blocks], ["text", "text", "text", "document", "image", "video"])
            self.assertEqual(blocks[0]["text"], "Header")
            self.assertEqual(blocks[1]["text"], "\n")
            self.assertEqual(blocks[2]["text"], "# Note\nhello")
            self.assertEqual(blocks[3]["mime_type"], "application/pdf")
            self.assertEqual(base64.b64decode(blocks[3]["data"]), b"%PDF-1.4\nhello")
            self.assertEqual(blocks[3]["resolution"], "low")
            self.assertEqual(
                blocks[3]["processing"],
                {"type": "static", "page_options": {"start_page": 1, "end_page": 3}},
            )
            self.assertEqual(blocks[4]["mime_type"], "image/png")
            self.assertEqual(blocks[5]["mime_type"], "video/mp4")

    def test_ultra_high_rejected_for_non_image(self):
        with tempfile.TemporaryDirectory() as tmp:
            pdf = Path(tmp) / "doc.pdf"
            pdf.write_bytes(b"%PDF-1.4")
            code, _, err = self.run_cli(
                ["yesno", "Check", "--file", str(pdf), "--resolution", "ultra_high", "--dry-run"]
            )
            self.assertEqual(code, 2)
            self.assertIn("ultra_high", err)

    def test_gs_uri_rejected(self):
        code, _, err = self.run_cli(
            ["yesno", "Check", "--uri", "application/pdf=gs://bucket/a.pdf", "--dry-run"]
        )
        self.assertEqual(code, 2)
        self.assertIn("gs://", err)

    def test_batch_questions_and_request_modes(self):
        questions_json = json.dumps(
            {
                "is_outage": {"type": "noul", "instructions": "Is there an outage?"},
                "prio": {
                    "type": "choice",
                    "instructions": "Priority?",
                    "criteria": {"p1": "Critical", "p2": "Normal"},
                },
            }
        )
        code, out, err = self.run_cli(
            ["batch", "--questions", questions_json, "--text", "503 everywhere", "--dry-run"]
        )
        self.assertEqual(code, 0, err)
        payload = json.loads(out)
        self.assertEqual(payload["input"], "503 everywhere")
        self.assertEqual(set(payload["questions"].keys()), {"is_outage", "prio"})

        request_json = json.dumps(
            {
                "input": "Inline input",
                "questions": {"ok": {"type": "noul", "instructions": "Is it ok?"}},
            }
        )
        code, out, err = self.run_cli(["batch", "--request", "-", "--dry-run"], stdin_text=request_json, is_tty=False)
        self.assertEqual(code, 0, err)
        self.assertEqual(json.loads(out)["input"], "Inline input")

    def test_api_key_precedence(self):
        with tempfile.TemporaryDirectory() as tmp:
            default_f = Path(tmp) / "default"
            env_f = Path(tmp) / "env"
            cli_f = Path(tmp) / "cli"
            default_f.write_text("from-default\n", encoding="utf-8")
            env_f.write_text("from-env-file\n", encoding="utf-8")
            cli_f.write_text("from-cli-file\n", encoding="utf-8")

            env = {
                "GEMINI_DECISIONS_DEFAULT_KEY_FILE": str(default_f),
                "GEMINI_DECISIONS_API_KEY_FILE": str(env_f),
                "GEMINI_API_KEY": "from-env",
            }
            self.assertEqual(MOD.resolve_api_key(str(cli_f), environ=env), "from-cli-file")
            self.assertEqual(MOD.resolve_api_key(None, environ=env), "from-env")
            del env["GEMINI_API_KEY"]
            self.assertEqual(MOD.resolve_api_key(None, environ=env), "from-env-file")
            del env["GEMINI_DECISIONS_API_KEY_FILE"]
            self.assertEqual(MOD.resolve_api_key(None, environ=env), "from-default")


if __name__ == "__main__":
    unittest.main()
