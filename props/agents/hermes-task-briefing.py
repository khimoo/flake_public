#!/usr/bin/env python3
"""Aggregate collected task snapshots and send a 1-screen briefing via Hermes push."""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Any


def load_items(path: Path) -> list[dict[str, Any]]:
    if not path.is_file():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        items = data.get("items", [])
        return items if isinstance(items, list) else []
    except (OSError, json.JSONDecodeError):
        return []


def parse_date(raw: str | None) -> date | None:
    if not raw:
        return None
    try:
        return date.fromisoformat(raw)
    except ValueError:
        return None


def filter_for_mode(
    mode: str,
    pinboard: list[dict[str, Any]],
    memex: list[dict[str, Any]],
    mail: list[dict[str, Any]],
    today: date,
) -> dict[str, list[dict[str, Any]]]:
    horizon = today + timedelta(days=15)
    if mode == "evening":
        p_out = [i for i in pinboard if i.get("urgency") == "immediate" or i.get("is_task") == "unsure"]
        m_out = [
            i for i in memex
            if i.get("status") in {" ", "/"}
            and ((d := parse_date(i.get("due"))) is not None and d <= today)
        ]
        mail_out = [i for i in mail if i.get("urgency") == "immediate"]
        return {"pinboard": p_out, "memex": m_out, "mail": mail_out}

    if mode == "weekly":
        cutoff = datetime.now(timezone.utc) - timedelta(days=7)
        p_stale = []
        for i in pinboard:
            fs = i.get("first_seen")
            try:
                if fs and datetime.fromisoformat(fs) <= cutoff:
                    p_stale.append(i)
            except ValueError:
                pass
        m_wait = [i for i in memex if i.get("status") == "w"]
        m_undated = [
            i for i in memex
            if i.get("status") == " "
            and i.get("due") is None
            and i.get("bucket") in {"LifeState/Action", "LifeLogs/Dailies"}
        ]
        return {"pinboard_stale": p_stale, "memex_waiting": m_wait, "memex_undated": m_undated[:20]}

    m_due = []
    for i in memex:
        if i.get("status") not in {" ", "/"}:
            continue
        due = parse_date(i.get("due"))
        sched = parse_date(i.get("scheduled"))
        start = parse_date(i.get("start"))
        if start is not None and start > today:
            continue
        if (
            i.get("status") == "/"
            or (due is not None and due <= horizon)
            or (sched is not None and sched <= today)
            or (i.get("has_life_tag") and sched is None)
        ):
            m_due.append(i)
    return {"pinboard": pinboard, "memex": m_due, "mail": mail}


def fallback_format(mode: str, bundle: dict[str, list[dict[str, Any]]], today: date) -> str:
    label = {"morning": "朝ブリーフィング", "evening": "夕方確認", "weekly": "週次棚卸し"}[mode]
    lines = [f"【{label} {today.isoformat()}】"]
    for key, items in bundle.items():
        if not items:
            continue
        lines.append(f"\n■ {key} ({len(items)}件)")
        for item in items[:10]:
            due = f" [期限:{item['due']}]" if item.get("due") else ""
            title = item.get("title", "(無題)")
            ref = item.get("ref", "")
            lines.append(f"- {title}{due} ({ref})")
    return "\n".join(lines)


def format_with_hermes(mode: str, bundle: dict[str, list[dict[str, Any]]], today: date, hermes_bin: str) -> str:
    prompt = (
        f"今日は {today.isoformat()} です。モードは {mode} です。\n"
        "次のJSONは pinboard・memex・mail から集めたタスク候補です。\n"
        "ルール:\n"
        "- 同一案件（例: memex の生活管理タスクと pinboard の郵便写真）は1行に名寄せし、両方の参照先を併記する。\n"
        "- スマホ1画面に収まる簡潔な日本語の箇条書き（最大12行）にまとめる。\n"
        "- 枠は「期限・支払い」「返信・連絡」「長期・生活管理(memex)」「要確認(unsure)」のうち該当するものだけ出す。\n"
        "- 前置きや挨拶は書かない。\n\n"
        f"{json.dumps(bundle, ensure_ascii=False)}"
    )
    proc = subprocess.run(
        [hermes_bin, "chat", "-Q", "--oneshot", "--max-turns", "4", "-q", prompt],
        capture_output=True,
        text=True,
        timeout=180,
    )
    text = proc.stdout.strip()
    if proc.returncode == 0 and text:
        return text
    return fallback_format(mode, bundle, today)


def deliver(message: str, hermes_bin: str) -> bool:
    proc = subprocess.run(
        [hermes_bin, "send", "--quiet", "--to", "push", "--file", "-"],
        input=message,
        text=True,
        capture_output=True,
        timeout=120,
    )
    if proc.returncode != 0:
        print(proc.stderr, file=sys.stderr)
    return proc.returncode == 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Send Hermes task briefing.")
    parser.add_argument("--mode", choices=("morning", "evening", "weekly"), required=True)
    parser.add_argument("--dry-run", action="store_true", help="Print briefing without sending push.")
    parser.add_argument("--no-llm", action="store_true", help="Use deterministic fallback formatter.")
    args = parser.parse_args()

    state_dir = Path(os.environ.get("TRIAGE_STATE_DIR", Path.home() / ".local/state/hermes-task-triage")).expanduser()
    hermes_bin = os.environ.get("HERMES_BIN", "hermes")
    today = date.today()

    pinboard = load_items(state_dir / "pinboard.json")
    memex = load_items(state_dir / "memex.json")
    mail = load_items(state_dir / "mail.json")

    bundle = filter_for_mode(args.mode, pinboard, memex, mail, today)
    if not any(bundle.values()):
        if args.dry_run:
            print("(no items)")
        return 0

    message = (
        fallback_format(args.mode, bundle, today)
        if args.no_llm
        else format_with_hermes(args.mode, bundle, today, hermes_bin)
    )
    if args.dry_run:
        print(message)
        return 0
    return 0 if deliver(message, hermes_bin) else 1


if __name__ == "__main__":
    sys.exit(main())