#!/usr/bin/env python3
"""CLI for the Gemini Decisions API (gemini-decision-1).

Uses only the Python standard library (no third-party packages).
Evaluates yes/no (noul), choice, score, or batched multi-question requests
against shared text, image, audio, video, or PDF/document inputs.
"""

from __future__ import annotations

import argparse
import base64
import json
import mimetypes
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any


DEFAULT_MODEL = "gemini-decision-1"
DEFAULT_ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/decisions"
DEFAULT_TIMEOUT = 60.0
QUESTION_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")

IMAGE_MIMES = {
    "image/png",
    "image/jpeg",
    "image/webp",
    "image/heic",
    "image/heif",
    "image/gif",
    "image/bmp",
    "image/tiff",
}

AUDIO_MIMES = {
    "audio/wav",
    "audio/mp3",
    "audio/mpeg",
    "audio/aiff",
    "audio/aac",
    "audio/ogg",
    "audio/flac",
    "audio/m4a",
    "audio/opus",
    "audio/webm",
    "audio/l16",
    "audio/alaw",
    "audio/mulaw",
}

VIDEO_MIMES = {
    "video/mp4",
    "video/mpeg",
    "video/mpg",
    "video/mov",
    "video/avi",
    "video/webm",
    "video/wmv",
    "video/x-flv",
    "video/3gpp",
}

DOCUMENT_MIMES = {
    "application/pdf",
    "text/csv",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    "application/vnd.ms-powerpoint",
    "application/vnd.oasis.opendocument.presentation",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "application/msword",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.template",
    "application/vnd.oasis.opendocument.text",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "application/vnd.ms-excel",
    "application/vnd.oasis.opendocument.spreadsheet",
}

EXT_TO_MIME = {
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".heic": "image/heic",
    ".heif": "image/heif",
    ".gif": "image/gif",
    ".bmp": "image/bmp",
    ".tif": "image/tiff",
    ".tiff": "image/tiff",
    ".wav": "audio/wav",
    ".mp3": "audio/mp3",
    ".aif": "audio/aiff",
    ".aiff": "audio/aiff",
    ".aac": "audio/aac",
    ".ogg": "audio/ogg",
    ".flac": "audio/flac",
    ".m4a": "audio/m4a",
    ".opus": "audio/opus",
    ".mp4": "video/mp4",
    ".mpeg": "video/mpeg",
    ".mpg": "video/mpg",
    ".mov": "video/mov",
    ".avi": "video/avi",
    ".webm": "video/webm",
    ".wmv": "video/wmv",
    ".flv": "video/x-flv",
    ".3gp": "video/3gpp",
    ".pdf": "application/pdf",
    ".csv": "text/csv",
    ".pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    ".ppt": "application/vnd.ms-powerpoint",
    ".odp": "application/vnd.oasis.opendocument.presentation",
    ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ".doc": "application/msword",
    ".dotx": "application/vnd.openxmlformats-officedocument.wordprocessingml.template",
    ".odt": "application/vnd.oasis.opendocument.text",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    ".xls": "application/vnd.ms-excel",
    ".ods": "application/vnd.oasis.opendocument.spreadsheet",
}

TEXT_EXTENSIONS = {
    ".txt",
    ".md",
    ".markdown",
    ".json",
    ".jsonl",
    ".yaml",
    ".yml",
    ".toml",
    ".py",
    ".rs",
    ".js",
    ".mjs",
    ".cjs",
    ".ts",
    ".tsx",
    ".jsx",
    ".sh",
    ".bash",
    ".zsh",
    ".fish",
    ".nix",
    ".star",
    ".kdl",
    ".html",
    ".htm",
    ".xml",
    ".css",
    ".sql",
    ".log",
    ".ini",
    ".cfg",
    ".conf",
    ".tex",
    ".typ",
    ".rst",
    ".adoc",
    ".c",
    ".h",
    ".cc",
    ".cpp",
    ".hpp",
    ".go",
    ".java",
}


class CliError(Exception):
    """User-facing validation or runtime error with an explicit exit code."""

    def __init__(self, message: str, exit_code: int = 2) -> None:
        super().__init__(message)
        self.exit_code = exit_code


def validate_question_id(qid: str) -> str:
    if not QUESTION_ID_RE.match(qid):
        raise CliError(f"invalid question id {qid!r}: must match {QUESTION_ID_RE.pattern}")
    return qid


def parse_pages(spec: str | None) -> tuple[int, int] | None:
    if spec is None:
        return None
    cleaned = spec.strip()
    if "-" in cleaned:
        start_s, sep, end_s = cleaned.partition("-")
        if not sep or "-" in end_s:
            raise CliError(f"invalid --pages format {spec!r}: expected N or START-END")
        try:
            start = int(start_s)
            end = int(end_s)
        except ValueError as exc:
            raise CliError(f"invalid --pages format {spec!r}: expected integers") from exc
    else:
        try:
            start = end = int(cleaned)
        except ValueError as exc:
            raise CliError(f"invalid --pages format {spec!r}: expected integer") from exc
    if start < 1 or end < start:
        raise CliError(f"invalid --pages range {spec!r}: start must be >= 1 and end >= start")
    return start, end


def split_mime_prefix(spec: str) -> tuple[str | None, str]:
    """Split optional 'type/subtype=VALUE' prefix without breaking values containing '='."""
    if "=" in spec:
        prefix, value = spec.split("=", 1)
        if "/" in prefix and not prefix.startswith(("http://", "https://", "/", ".")):
            return prefix.strip().lower(), value
    return None, spec


def block_type_for_mime(mime_type: str) -> str:
    if mime_type in IMAGE_MIMES:
        return "image"
    if mime_type in AUDIO_MIMES:
        return "audio"
    if mime_type in VIDEO_MIMES:
        return "video"
    if mime_type in DOCUMENT_MIMES:
        return "document"
    raise CliError(f"unsupported MIME type for Decisions API: {mime_type!r}")


def guess_mime_from_name(name: str) -> str | None:
    ext = Path(name).suffix.lower()
    if ext in EXT_TO_MIME:
        return EXT_TO_MIME[ext]
    guessed, _ = mimetypes.guess_type(name)
    if guessed == "video/quicktime":
        return "video/mov"
    if guessed == "audio/x-wav":
        return "audio/wav"
    if guessed == "audio/x-m4a":
        return "audio/m4a"
    return guessed


def build_file_block(
    spec: str,
    resolution: str | None = None,
    pages: tuple[int, int] | None = None,
) -> dict[str, Any]:
    explicit_mime, raw_path = split_mime_prefix(spec)
    path = Path(raw_path).expanduser()
    if not path.is_file():
        raise CliError(f"input file not found: {path}")

    ext = path.suffix.lower()
    if explicit_mime is None and ext in TEXT_EXTENSIONS:
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError as exc:
            raise CliError(f"text input file is not valid UTF-8: {path}") from exc
        if not text:
            raise CliError(f"input file is empty: {path}")
        return {"type": "text", "text": text}

    if explicit_mime == "text/plain":
        text = path.read_text(encoding="utf-8")
        if not text:
            raise CliError(f"input file is empty: {path}")
        return {"type": "text", "text": text}

    mime_type = explicit_mime or guess_mime_from_name(path.name)
    if not mime_type:
        raise CliError(
            f"cannot infer MIME type for {path}: pass explicit prefix like application/pdf={path}"
        )

    btype = block_type_for_mime(mime_type)
    raw_bytes = path.read_bytes()
    if not raw_bytes:
        raise CliError(f"input file is empty: {path}")

    block: dict[str, Any] = {
        "type": btype,
        "data": base64.b64encode(raw_bytes).decode("ascii"),
        "mime_type": mime_type,
    }
    apply_media_options(block, btype, resolution=resolution, pages=pages)
    return block


def build_uri_block(
    spec: str,
    resolution: str | None = None,
    pages: tuple[int, int] | None = None,
) -> dict[str, Any]:
    explicit_mime, uri = split_mime_prefix(spec)
    uri = uri.strip()
    if not uri:
        raise CliError("empty --uri value")
    parsed = urllib.parse.urlparse(uri)
    if parsed.scheme == "gs":
        raise CliError("gs:// URIs are not supported by the Decisions API; use HTTPS or Files API URIs")
    if parsed.scheme not in {"http", "https"}:
        raise CliError(f"unsupported URI scheme in {uri!r}: expected http(s)://")

    mime_type = explicit_mime
    if mime_type is None:
        host = (parsed.hostname or "").lower()
        if host in {"youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"}:
            mime_type = "video/mp4"
        else:
            mime_type = guess_mime_from_name(parsed.path)
    if not mime_type:
        raise CliError(
            f"cannot infer MIME type for URI {uri!r}: pass explicit prefix like application/pdf={uri}"
        )

    btype = block_type_for_mime(mime_type)
    block: dict[str, Any] = {
        "type": btype,
        "uri": uri,
        "mime_type": mime_type,
    }
    apply_media_options(block, btype, resolution=resolution, pages=pages)
    return block


def apply_media_options(
    block: dict[str, Any],
    btype: str,
    resolution: str | None,
    pages: tuple[int, int] | None,
) -> None:
    if resolution is not None:
        if btype == "audio":
            raise CliError("--resolution is not supported for audio inputs")
        if resolution == "ultra_high" and btype != "image":
            raise CliError("--resolution ultra_high is only supported for image inputs")
        block["resolution"] = resolution
    if pages is not None and btype == "document":
        start_page, end_page = pages
        block["processing"] = {
            "type": "static",
            "page_options": {
                "start_page": start_page,
                "end_page": end_page,
            },
        }


def collect_input_blocks(
    texts: list[str],
    files: list[str],
    uris: list[str],
    stdin_text: str | None,
    resolution: str | None,
    pages: tuple[int, int] | None,
) -> list[dict[str, Any]]:
    blocks: list[dict[str, Any]] = []
    for text in texts:
        if not text:
            continue
        if blocks and blocks[-1]["type"] == "text":
            blocks.append({"type": "text", "text": "\n"})
        blocks.append({"type": "text", "text": text})
    for spec in files:
        block = build_file_block(spec, resolution=resolution, pages=pages)
        if block["type"] == "text" and blocks and blocks[-1]["type"] == "text":
            blocks.append({"type": "text", "text": "\n"})
        blocks.append(block)
    for spec in uris:
        blocks.append(build_uri_block(spec, resolution=resolution, pages=pages))
    if not blocks and stdin_text:
        blocks.append({"type": "text", "text": stdin_text})
    return blocks


def normalize_input_payload(blocks: list[dict[str, Any]]) -> str | list[dict[str, Any]]:
    if not blocks:
        raise CliError("no input provided: pass --text, --file, --uri, or pipe text via stdin")
    if len(blocks) == 1 and blocks[0]["type"] == "text":
        return blocks[0]["text"]
    return blocks


def parse_choice_options(options: list[str]) -> dict[str, str]:
    if len(options) < 2:
        raise CliError("choice requires at least 2 --option entries")
    if len(options) > 255:
        raise CliError("choice supports at most 255 --option entries")
    criteria: dict[str, str] = {}
    for raw in options:
        if "=" in raw:
            key, desc = raw.split("=", 1)
        else:
            key, desc = raw, ""
        if not key or key != key.strip():
            raise CliError(f"invalid option key {key!r}: must be non-empty with no leading/trailing whitespace")
        if any(ord(ch) < 32 or ord(ch) == 127 for ch in key):
            raise CliError(f"invalid option key {key!r}: control characters are not allowed")
        if key in criteria:
            raise CliError(f"duplicate option key: {key!r}")
        criteria[key] = desc
    return criteria


def parse_score_levels(levels: list[str]) -> list[str]:
    if len(levels) < 2:
        raise CliError("score requires at least 2 --level entries")
    if len(levels) > 255:
        raise CliError("score supports at most 255 --level entries")
    for idx, level in enumerate(levels):
        if not level.strip():
            raise CliError(f"score --level #{idx} must be non-empty")
    return list(levels)


def load_json_arg(raw: str, stdin_stream: Any) -> Any:
    if raw == "-":
        text = stdin_stream.read()
        source = "stdin"
    else:
        path = Path(raw).expanduser()
        if path.is_file():
            text = path.read_text(encoding="utf-8")
            source = str(path)
        else:
            text = raw
            source = "argument"
    try:
        return json.loads(text)
    except json.JSONDecodeError as exc:
        raise CliError(f"invalid JSON from {source}: {exc}") from exc


def validate_questions_map(questions: Any) -> dict[str, Any]:
    if not isinstance(questions, dict) or not questions:
        raise CliError("questions must be a non-empty JSON object mapping question IDs to definitions")
    if len(questions) > 1000:
        raise CliError("at most 1,000 questions are allowed per request")
    for qid, qdef in questions.items():
        if not isinstance(qid, str):
            raise CliError("question IDs must be strings")
        validate_question_id(qid)
        if not isinstance(qdef, dict):
            raise CliError(f"question {qid!r} must be a JSON object")
        qtype = qdef.get("type")
        if qtype not in {"noul", "choice", "score"}:
            raise CliError(f"question {qid!r} has invalid type {qtype!r}: expected noul, choice, or score")
        if not qdef.get("instructions"):
            raise CliError(f"question {qid!r} is missing non-empty instructions")
        if qtype == "choice":
            crit = qdef.get("criteria")
            if not isinstance(crit, dict) or not (2 <= len(crit) <= 255):
                raise CliError(f"choice question {qid!r} requires criteria object with 2..255 options")
        elif qtype == "score":
            crit = qdef.get("criteria")
            if not isinstance(crit, list) or not (2 <= len(crit) <= 255):
                raise CliError(f"score question {qid!r} requires criteria list with 2..255 levels")
    return questions


def resolve_api_key(
    api_key_file: str | None = None,
    environ: dict[str, str] | None = None,
) -> str:
    env = os.environ if environ is None else environ

    if api_key_file:
        path = Path(api_key_file).expanduser()
        if not path.is_file():
            raise CliError(f"API key file not found: {path}", exit_code=1)
        key = path.read_text(encoding="utf-8").strip()
        if not key:
            raise CliError(f"API key file is empty: {path}", exit_code=1)
        return key

    env_key = env.get("GEMINI_API_KEY", "").strip()
    if env_key:
        return env_key

    for env_name in ("GEMINI_DECISIONS_API_KEY_FILE", "GEMINI_DECISIONS_DEFAULT_KEY_FILE"):
        candidate = env.get(env_name, "").strip()
        if candidate:
            path = Path(candidate).expanduser()
            if path.is_file():
                key = path.read_text(encoding="utf-8").strip()
                if key:
                    return key
            if env_name == "GEMINI_DECISIONS_API_KEY_FILE":
                raise CliError(f"API key file from {env_name} not found or empty: {path}", exit_code=1)

    fallback = Path.home() / ".config/gemini/api-key"
    if fallback.is_file():
        key = fallback.read_text(encoding="utf-8").strip()
        if key:
            return key

    raise CliError(
        "Gemini API key not found: set GEMINI_API_KEY, --api-key-file, or place a key at ~/.config/gemini/api-key",
        exit_code=1,
    )


def call_decisions_api(
    payload: dict[str, Any],
    api_key: str,
    endpoint: str = DEFAULT_ENDPOINT,
    timeout: float = DEFAULT_TIMEOUT,
) -> dict[str, Any]:
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        endpoint,
        data=body,
        method="POST",
        headers={
            "x-goog-api-key": api_key,
            "Content-Type": "application/json",
            "User-Agent": "gemini-decide",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace").strip()
        raise CliError(f"Decisions API returned HTTP {exc.code}: {detail}", exit_code=1) from exc
    except urllib.error.URLError as exc:
        raise CliError(f"Decisions API network error: {exc.reason}", exit_code=1) from exc


def build_common_parser() -> argparse.ArgumentParser:
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument(
        "--text",
        action="append",
        default=[],
        help="Input text block (repeatable).",
    )
    common.add_argument(
        "--file",
        action="append",
        default=[],
        help="Input file path (text, image, audio, video, PDF/document; optional MIME=PATH prefix; repeatable).",
    )
    common.add_argument(
        "--uri",
        action="append",
        default=[],
        help="Input HTTPS or Files API URI (optional MIME=URI prefix; repeatable).",
    )
    common.add_argument(
        "--resolution",
        choices=["low", "medium", "high", "ultra_high"],
        default=None,
        help="Media resolution for image, video, and document blocks (ultra_high is image-only).",
    )
    common.add_argument(
        "--pages",
        default=None,
        help="1-indexed page range for paginated documents (e.g. 1-5 or 3).",
    )
    common.add_argument(
        "--model",
        default=None,
        help=f"Model ID (default: env GEMINI_DECISIONS_MODEL or {DEFAULT_MODEL}).",
    )
    common.add_argument(
        "--endpoint",
        default=None,
        help="Override Decisions API endpoint URL (default: env GEMINI_DECISIONS_ENDPOINT or v1beta).",
    )
    common.add_argument(
        "--api-key-file",
        default=None,
        help="Read Gemini API key from this file (overrides GEMINI_API_KEY and default key file).",
    )
    common.add_argument(
        "--timeout",
        type=float,
        default=DEFAULT_TIMEOUT,
        help=f"HTTP timeout in seconds (default: {int(DEFAULT_TIMEOUT)}).",
    )
    common.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the JSON request body without sending an HTTP request.",
    )
    return common


def build_parser() -> argparse.ArgumentParser:
    common = build_common_parser()
    parser = argparse.ArgumentParser(
        prog="gemini-decide",
        description="Call the Gemini Decisions API (gemini-decision-1) from the command line.",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_yesno = sub.add_parser(
        "yesno",
        parents=[common],
        help="Evaluate a single yes/no (noul) question.",
    )
    p_yesno.add_argument("instructions", help="Yes/no question to evaluate against the input.")
    p_yesno.add_argument("--id", dest="question_id", default="answer", help="Question ID (default: answer).")
    p_yesno.add_argument("--true-desc", default=None, help="Optional criteria description for true/yes.")
    p_yesno.add_argument("--false-desc", default=None, help="Optional criteria description for false/no.")
    p_yesno.add_argument(
        "--check-threshold",
        type=float,
        default=None,
        help="Exit 0 if noul >= threshold else 1 (threshold must be between 0 and 1).",
    )
    p_yesno.add_argument("--raw", action="store_true", help="Print only the yes probability (noul).")

    p_choice = sub.add_parser(
        "choice",
        parents=[common],
        help="Pick one option from a fixed list (2..255 choices).",
    )
    p_choice.add_argument("instructions", help="Classification question to evaluate against the input.")
    p_choice.add_argument(
        "--option",
        action="append",
        required=True,
        help="Candidate option as KEY or KEY=DESCRIPTION (repeatable, 2..255 options).",
    )
    p_choice.add_argument("--id", dest="question_id", default="answer", help="Question ID (default: answer).")
    p_choice.add_argument("--raw", action="store_true", help="Print only the winning choice key.")

    p_score = sub.add_parser(
        "score",
        parents=[common],
        help="Rate the input against ordered rubric levels (2..255 levels, 0-indexed).",
    )
    p_score.add_argument("instructions", help="Scoring question to evaluate against the input.")
    p_score.add_argument(
        "--level",
        action="append",
        required=True,
        help="Ordered level description from lowest (0) to highest (repeatable, 2..255 levels).",
    )
    p_score.add_argument("--id", dest="question_id", default="answer", help="Question ID (default: answer).")
    p_score.add_argument("--raw", action="store_true", help="Print only the weighted expected score.")

    p_batch = sub.add_parser(
        "batch",
        parents=[common],
        help="Evaluate up to 1,000 mixed questions in one request.",
    )
    group = p_batch.add_mutually_exclusive_group(required=True)
    group.add_argument(
        "--questions",
        help="Path to JSON file, inline JSON string, or '-' for stdin containing the questions map.",
    )
    group.add_argument(
        "--request",
        help="Path to JSON file, inline JSON string, or '-' for stdin containing {input, questions[, model]}.",
    )

    return parser


def build_payload(
    args: argparse.Namespace,
    stdin_stream: Any,
    stdin_is_tty: bool,
    environ: dict[str, str] | None = None,
) -> dict[str, Any]:
    env = os.environ if environ is None else environ
    model = args.model or env.get("GEMINI_DECISIONS_MODEL", "").strip() or DEFAULT_MODEL
    pages = parse_pages(args.pages)

    if args.command == "batch" and args.request is not None:
        req_obj = load_json_arg(args.request, stdin_stream)
        if not isinstance(req_obj, dict):
            raise CliError("--request JSON must be an object with 'questions' (and 'input')")
        questions = validate_questions_map(req_obj.get("questions"))
        has_cli_input = bool(args.text or args.file or args.uri)
        if "input" in req_obj and has_cli_input:
            raise CliError("cannot combine 'input' inside --request with --text/--file/--uri")
        if "input" in req_obj:
            input_payload = req_obj["input"]
            if not input_payload:
                raise CliError("'input' inside --request cannot be empty")
        else:
            stdin_text = None if (args.request == "-" or stdin_is_tty) else stdin_stream.read()
            blocks = collect_input_blocks(args.text, args.file, args.uri, stdin_text, args.resolution, pages)
            input_payload = normalize_input_payload(blocks)
        final_model = args.model or req_obj.get("model") or model
        return {
            "model": final_model,
            "input": input_payload,
            "questions": questions,
        }

    stdin_consumed = args.command == "batch" and args.questions == "-"
    stdin_text = None
    if not stdin_consumed and not (args.text or args.file or args.uri) and not stdin_is_tty:
        stdin_text = stdin_stream.read()

    blocks = collect_input_blocks(args.text, args.file, args.uri, stdin_text, args.resolution, pages)
    input_payload = normalize_input_payload(blocks)

    if args.command == "batch":
        raw_questions = load_json_arg(args.questions, stdin_stream)
        questions = validate_questions_map(raw_questions)
    elif args.command == "yesno":
        qid = validate_question_id(args.question_id)
        if args.check_threshold is not None and not (0.0 < args.check_threshold < 1.0):
            raise CliError("--check-threshold must be strictly between 0 and 1 (noul falls in [0.01, 0.99])")
        qdef: dict[str, Any] = {
            "type": "noul",
            "instructions": args.instructions,
        }
        criteria: dict[str, str] = {}
        if args.true_desc is not None:
            criteria["true_description"] = args.true_desc
        if args.false_desc is not None:
            criteria["false_description"] = args.false_desc
        if criteria:
            qdef["criteria"] = criteria
        questions = {qid: qdef}
    elif args.command == "choice":
        qid = validate_question_id(args.question_id)
        questions = {
            qid: {
                "type": "choice",
                "instructions": args.instructions,
                "criteria": parse_choice_options(args.option),
            }
        }
    elif args.command == "score":
        qid = validate_question_id(args.question_id)
        questions = {
            qid: {
                "type": "score",
                "instructions": args.instructions,
                "criteria": parse_score_levels(args.level),
            }
        }
    else:
        raise CliError(f"unknown command: {args.command}")

    return {
        "model": model,
        "input": input_payload,
        "questions": questions,
    }


def format_output(args: argparse.Namespace, response: dict[str, Any]) -> tuple[str, int]:
    exit_code = 0
    if args.command == "yesno":
        ans = response.get("answers", {}).get(args.question_id)
        if not isinstance(ans, dict) or "noul" not in ans:
            raise CliError(f"missing yes/no answer for {args.question_id!r} in response", exit_code=1)
        if args.check_threshold is not None and float(ans["noul"]) < args.check_threshold:
            exit_code = 1
        if args.raw:
            return str(ans["noul"]), exit_code
    elif args.command == "choice" and args.raw:
        ans = response.get("answers", {}).get(args.question_id)
        if not isinstance(ans, dict) or "choice" not in ans:
            raise CliError(f"missing choice answer for {args.question_id!r} in response", exit_code=1)
        return str(ans["choice"]), 0
    elif args.command == "score" and args.raw:
        ans = response.get("answers", {}).get(args.question_id)
        if not isinstance(ans, dict) or "score" not in ans:
            raise CliError(f"missing score answer for {args.question_id!r} in response", exit_code=1)
        return str(ans["score"]), 0

    return json.dumps(response, ensure_ascii=False, indent=2), exit_code


def main(
    argv: list[str] | None = None,
    *,
    stdin_stream: Any = None,
    stdin_is_tty: bool | None = None,
    environ: dict[str, str] | None = None,
    caller: Any = None,
) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    stream = sys.stdin if stdin_stream is None else stdin_stream
    is_tty = stream.isatty() if stdin_is_tty is None else stdin_is_tty
    env = os.environ if environ is None else environ

    try:
        payload = build_payload(args, stream, is_tty, environ=env)
        if args.dry_run:
            print(json.dumps(payload, ensure_ascii=False, indent=2))
            return 0

        api_key = resolve_api_key(args.api_key_file, environ=env)
        endpoint = args.endpoint or env.get("GEMINI_DECISIONS_ENDPOINT", "").strip() or DEFAULT_ENDPOINT
        invoke = call_decisions_api if caller is None else caller
        response = invoke(payload, api_key, endpoint=endpoint, timeout=args.timeout)
        output, exit_code = format_output(args, response)
        print(output)
        return exit_code
    except CliError as exc:
        print(f"gemini-decide: {exc}", file=sys.stderr)
        return exc.exit_code


if __name__ == "__main__":
    raise SystemExit(main())
