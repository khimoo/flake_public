import json
import os
import subprocess
import sys
import tempfile
import unittest
from datetime import date, timedelta
from pathlib import Path

# Stands in for hermes.
FAKE = """#!{python}
import json, os, sys
from pathlib import Path
fake = Path({fake!r})
name, args = Path(sys.argv[0]).name, sys.argv[1:]
if name == "hermes" and args[0] == "send":
    if (fake / "offline").exists():
        sys.exit(1)
    with (fake / "sent").open("a") as f:
        f.write(json.dumps(sys.stdin.read()) + "\\n")
if name == "hermes" and args[0] == "chat":
    print((fake / "answer").read_text())
"""
THESIS = "LifeState/Action/卒論.md"


def in_days(days):
    return (date.today() + timedelta(days=days)).isoformat()


def memex(title, status=" ", context="mobile", **columns):
    return {
        "origin_key": f"memex:{THESIS}:{title}",
        "ref_path": THESIS,
        "raw_line": title,
        "title": title,
        "bucket": "LifeLogs/Dailies" if context == "mobile" else "LifeState/Action",
        "status": status,
        "urgency": "later",
        "due": None,
        "scheduled": None,
        "start_date": None,
        "has_life_tag": False,
        **columns,
    }


def pinboard(name):
    return {
        "origin_key": f"pinboard:{name}",
        "ref_path": f"/board/{name}",
        "title": name,
        "is_task": "yes",
        "urgency": "soon",
        "source_type": "paper_mail",
    }


class TaskTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.fake = self.root / "fake"
        (self.fake / "bin").mkdir(parents=True)
        fake = FAKE.format(python=sys.executable, fake=str(self.fake))
        tools = {"hermes": fake, "hermes-task": f'#!/bin/sh\nexec {sys.executable} "$TASK_UNDER_TEST" "$@"\n'}
        for name, text in tools.items():
            tool = self.fake / "bin" / name
            tool.write_text(text)
            tool.chmod(0o755)
        (self.fake / "answer").write_text("no JSON")
        self.env = {
            **os.environ,
            "PATH": f"{self.fake / 'bin'}:{os.environ['PATH']}",
            "TRIAGE_STATE_DIR": str(self.root / "server"),
        }

    def run_tool(self, *command, stdin="", status=0):
        proc = subprocess.run(command, input=stdin, env=self.env, capture_output=True, text=True)
        self.assertEqual(proc.returncode, status, proc.stderr)
        self.assertNotIn("Traceback", proc.stderr)
        return proc.stdout

    def task(self, *args, **kwargs):
        return self.run_tool("hermes-task", *args, **kwargs)

    def ingest(self, **snapshot):
        self.task("ingest", stdin=json.dumps(snapshot))

    def listed(self, *statuses):
        flags = [flag for status in statuses for flag in ("--status", status)]
        return {task["title"]: task for task in json.loads(self.task("list", "--json", *flags))["tasks"]}

    def tick(self, status=0):
        self.task("next", "--context", "mobile", "--offer", "--push", status=status)
        path = self.fake / "sent"
        messages = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
        path.unlink(missing_ok=True)
        return messages


class QueueTest(TaskTest):
    def test_one_task_is_out_at_a_time_until_the_phone_has_none_left(self):
        self.ingest(
            memex=[memex("書く", context="pc"), memex("家賃", due=in_days(1)), memex("返信")],
            pinboard=[pinboard("bill.png")],
        )
        (message,) = self.tick()
        self.assertIn("家賃", message)
        self.assertEqual(self.tick(), [])
        self.assertEqual(list(self.listed("offered")), ["家賃"])

        self.assertIn("bill.png", self.task("done", "--next", "--no-flush"))
        self.assertIn("返信", self.task("done", "--next", "--no-flush"))
        self.assertNotIn("書く", self.task("done", "--next", "--no-flush"))
        self.assertEqual(self.listed("offered"), {})
        self.assertEqual(self.tick(), [])
        self.assertIn("書く", self.task("next", "--context", "pc", "--offer"))

        queued = json.loads(self.task("pending-writebacks", "--json"))["writebacks"]
        self.assertEqual(
            [(w["kind"], w["payload"].get("raw_line") or w["payload"]["path"]) for w in queued],
            [("memex_status", "家賃"), ("pinboard_remove", "/board/bill.png"), ("memex_status", "返信")],
        )

    def test_a_task_whose_notification_failed_is_sent_by_the_next_run(self):
        self.ingest(memex=[memex("返信")])
        (self.fake / "offline").touch()
        self.assertEqual(self.tick(status=1), [])
        (self.fake / "offline").unlink()
        self.assertEqual(len(self.tick()), 1)
        self.assertEqual(self.tick(), [])

    def test_the_model_can_reserve_a_task_for_the_pc_and_its_failure_blocks_nothing(self):
        self.ingest(memex=[memex("返信")])
        (self.fake / "answer").write_text('ok: {"context": "pc", "urgency": "soon", "prep": "下書きを貼る"}')
        self.assertEqual(self.tick(), [])
        self.assertIn("下書きを貼る", self.task("next", "--context", "pc"))
        self.ingest(memex=[memex("返信"), memex("電話")])
        (self.fake / "answer").write_text("{broken")
        self.assertEqual(len(self.tick()), 1)

    def test_a_repeated_answer_leaves_the_following_task_alone(self):
        self.ingest(memex=[memex("返信"), memex("電話")])
        self.tick()
        number = str(self.listed("offered")["返信"]["id"])
        for _ in range(2):
            self.assertIn("電話", self.task("done", number, "--next", "--no-flush"))
        self.assertEqual(len(json.loads(self.task("pending-writebacks"))["writebacks"]), 1)

    def test_what_the_user_does_in_memex_wins(self):
        self.ingest(memex=[memex("返信"), memex("電話"), memex("振込")])
        self.ingest(memex=[memex("電話", status="w"), memex("振込", status="s")])
        self.assertEqual(
            {title: task["status"] for title, task in self.listed("waiting", "done", "dismissed").items()},
            {"返信": "done", "電話": "waiting", "振込": "dismissed"},
        )
        self.ingest(memex=[memex("返信"), memex("電話"), memex("振込")])
        self.assertEqual(len(self.listed("ready")), 3)
        self.ingest(pinboard=[])
        self.assertEqual(len(self.listed("ready")), 3)

    def test_a_snapshot_from_before_an_answer_does_not_undo_it(self):
        self.ingest(memex=[memex("返信"), memex("電話")])
        self.task("done", str(self.listed()["返信"]["id"]), "--no-flush")
        self.task("wait", str(self.listed()["電話"]["id"]), "--reason", "折り返し", "--no-flush")
        self.task("add", "--title", "振込", "--memex-file", THESIS, "--no-flush")
        self.ingest(memex=[memex("返信"), memex("電話")])
        self.assertEqual(
            {title: task["status"] for title, task in self.listed().items()}, {"電話": "waiting", "振込": "inbox"}
        )

    def test_a_pinboard_item_that_was_answered_never_returns(self):
        board = [pinboard("bill.png"), pinboard("meme.png"), pinboard("letter.png")]
        self.ingest(pinboard=board)
        items = self.listed()
        self.task("done", str(items["bill.png"]["id"]), "--no-flush")
        self.task("dismiss", str(items["meme.png"]["id"]), "--no-flush")
        self.ingest(pinboard=board)
        self.assertEqual(list(self.listed()), ["letter.png"])

    def test_a_snoozed_task_comes_back_and_a_task_for_the_pc_leaves_the_phone(self):
        self.ingest(memex=[memex("返信"), memex("電話")])
        self.tick()
        number = str(self.listed("offered")["返信"]["id"])
        self.assertIn("電話", self.task("snooze", number, "--next"))
        self.assertEqual(list(self.listed("snoozed")), ["返信"])
        self.task("snooze", number, "--until", in_days(-1))
        self.assertIn("返信", self.task("snooze", "--to-pc", "--next"))
        self.assertEqual(self.listed("ready")["電話"]["context"], "pc")


if __name__ == "__main__":
    unittest.main()
