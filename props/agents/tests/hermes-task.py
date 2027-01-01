import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from datetime import date, timedelta
from pathlib import Path

FAKE = """#!{python}
import json, os, sys
from pathlib import Path
fake = Path({fake!r})
name, args = Path(sys.argv[0]).name, sys.argv[1:]
if name == "ssh":
    if (fake / "asleep").exists():
        sys.exit(255)
    while args[0] == "-o":
        args = args[2:]
    os.execvp("sh", ["sh", "-c", " ".join(args[1:])])
if name == "gemini-decide":
    text = sys.stdin.read()
    with (fake / "asked").open("a") as f:
        f.write(json.dumps(text) + "\\n")
    if (fake / "no-verdict").exists():
        sys.exit(1)
    print(json.dumps({{"answers": {{"is_task": {{"noul": 0.1 if "広告" in text else 0.9}}}}}}))
if name == "hermes" and args[0] == "send":
    if (fake / "offline").exists():
        sys.exit(1)
    with (fake / "sent").open("a") as f:
        f.write(json.dumps(sys.stdin.read()) + "\\n")
if name == "hermes" and args[0] == "chat":
    if args[args.index("-t") + 1] != "no_mcp":
        sys.exit("unknown or invalid toolset name")
    model = args[args.index("-m") + 1]
    with (fake / "chats").open("a") as f:
        f.write(json.dumps({{"model": model, "args": args, "prompt": sys.stdin.read()}}) + "\\n")
    answer = fake / f"answer-{{model}}"
    if not answer.exists():
        sys.exit(1)
    print(answer.read_text())
if name == "qml-media-pinboard":
    board = Path(os.environ["BOARD_JSON"])
    cards = json.loads(board.read_text())["cards"]
    board.write_text(json.dumps({{"cards": [c for c in cards if c["path"] != args[1]]}}))
"""
ANSWER = """```json
{"context": "%s", "urgency": "soon"}
```

%s"""
SCRIPTS = {"hermes-task": "TASK_UNDER_TEST", "hermes-task-collect": "COLLECT_UNDER_TEST"}
THESIS = "LifeState/Action/卒論.md"
GLODA = """
CREATE TABLE folderLocations (id INTEGER PRIMARY KEY, folderURI TEXT NOT NULL, dirtyStatus INTEGER NOT NULL,
  name TEXT NOT NULL, indexingPriority INTEGER NOT NULL);
CREATE TABLE conversations (id INTEGER PRIMARY KEY, subject TEXT NOT NULL, oldestMessageDate INTEGER,
  newestMessageDate INTEGER);
CREATE TABLE messages (id INTEGER PRIMARY KEY, folderID INTEGER, messageKey INTEGER, conversationID INTEGER NOT NULL,
  date INTEGER, headerMessageID TEXT, deleted INTEGER NOT NULL default 0, jsonAttributes TEXT,
  notability INTEGER NOT NULL default 0);
CREATE TABLE messageAttributes (conversationID INTEGER, messageID INTEGER, attributeID INTEGER, value NUMERIC);
CREATE TABLE messagesText_content (docid INTEGER PRIMARY KEY, c0body, c1subject, c2attachmentNames, c3author, c4recipients);
"""
FOLDERS = {
    "INBOX": 50, "Sent": 60, "Trash": -1,
    **dict.fromkeys(("要対応", "学校", "スカウト", "プロモ", "Archive", "下書き"), 20),
}
FROM_ME, MAILING_LIST = 54, 56
TASKS_BEFORE_MAIL = """
CREATE TABLE tasks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  origin TEXT NOT NULL CHECK(origin IN ('memex', 'pinboard', 'hermes')),
  origin_key TEXT NOT NULL UNIQUE,
  ref_path TEXT,
  raw_line TEXT,
  title TEXT NOT NULL,
  status TEXT NOT NULL CHECK(status IN ('inbox', 'ready', 'offered', 'waiting', 'snoozed', 'done', 'dismissed')),
  context TEXT NOT NULL DEFAULT 'mobile' CHECK(context IN ('mobile', 'pc')),
  urgency TEXT NOT NULL DEFAULT 'soon' CHECK(urgency IN ('immediate', 'soon', 'later', 'unsure')),
  source_type TEXT NOT NULL DEFAULT 'other',
  due TEXT,
  scheduled TEXT,
  start_date TEXT,
  has_life_tag INTEGER NOT NULL DEFAULT 0,
  wait_reason TEXT,
  snooze_until TEXT,
  prep TEXT,
  delivered_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE UNIQUE INDEX idx_single_offered ON tasks((1)) WHERE status = 'offered';
CREATE TABLE writebacks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  task_id INTEGER REFERENCES tasks(id),
  kind TEXT NOT NULL CHECK(kind IN ('memex_status', 'memex_append_task', 'memex_create_note', 'pinboard_remove')),
  payload_json TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending' CHECK(state IN ('pending', 'applied', 'conflict')),
  detail TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
INSERT INTO tasks (id, origin, origin_key, ref_path, raw_line, title, status, due, prep, created_at, updated_at) VALUES
  (3, 'memex', 'memex:a', 'LifeState/Action/卒論.md', '返信', '返信', 'offered', '2026-12-30', '下書きを貼る', '2026-12-01', '2026-12-02'),
  (7, 'pinboard', 'pinboard:b', '/board/bill.png', NULL, 'bill.png', 'done', NULL, NULL, '2026-12-01', '2026-12-02');
INSERT INTO writebacks (id, task_id, kind, payload_json, created_at, updated_at)
  VALUES (5, 7, 'pinboard_remove', '{"path": "/board/bill.png"}', '2026-12-02', '2026-12-02');
"""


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


def mail(title, uid="1@example.org", **columns):
    return {
        "origin_key": "mail:1",
        "ref_path": f"mid:{uid}",
        "raw_line": uid,
        "title": title,
        "detail": f"Subject: {title}",
        "is_task": "yes",
        "urgency": "soon",
        "source_type": "email",
        **columns,
    }


class TaskTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.vault = self.root / "memex"
        self.board = self.root / "board" / "board.json"
        self.fake = self.root / "fake"
        for directory in (self.vault / "LifeState/Action", self.board.parent, self.fake / "bin"):
            directory.mkdir(parents=True)
        fake = FAKE.format(python=sys.executable, fake=str(self.fake))
        tools = dict.fromkeys(("ssh", "gemini-decide", "hermes", "qml-media-pinboard"), fake)
        tools |= {name: f'#!/bin/sh\nexec {sys.executable} "${variable}" "$@"\n' for name, variable in SCRIPTS.items()}
        for name, text in tools.items():
            tool = self.fake / "bin" / name
            tool.write_text(text)
            tool.chmod(0o755)
        self.desktop = self.fake / "desktop"
        self.desktop.touch()
        models = [
            {"provider": "local-router", "model": "local", "health_url": self.desktop.as_uri()},
            {"provider": "claude-cli", "model": "opus"},
        ]
        models_file = self.root / "models.json"
        models_file.write_text(json.dumps(models))
        format_dir = self.root / "pylib"
        format_dir.mkdir()
        format_src = Path(os.environ.get("FORMAT_UNDER_TEST", Path(__file__).resolve().parents[1] / "hermes_memex_format.py"))
        (format_dir / "hermes_memex_format.py").write_text(format_src.read_text())
        self.env = {
            **os.environ,
            "PATH": f"{self.fake / 'bin'}:{os.environ['PATH']}",
            "PYTHONPATH": str(format_dir),
            "TRIAGE_STATE_DIR": str(self.root / "server"),
            "STATE_DIR": str(self.root / "collector"),
            "MEMEX_DIR": str(self.vault),
            "BOARD_JSON": str(self.board),
            "THUNDERBIRD_DIR": str(self.root / "thunderbird"),
            "REMOTE_HOST": "server",
            "WORKSTATION_HOST": "workstation",
            "TASK_ORDER": "deadline scheduled paperwork oldest",
            "TASK_REMIND_DAYS": "3",
            "TASK_MODELS_FILE": str(models_file),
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

    def answer(self, model, text):
        (self.fake / f"answer-{model}").write_text(text)

    def chats(self):
        path = self.fake / "chats"
        chats = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
        path.unlink(missing_ok=True)
        return chats

    def listed(self, *statuses):
        flags = [flag for status in statuses for flag in ("--status", status)]
        return {task["title"]: task for task in json.loads(self.task("list", "--json", *flags))["tasks"]}

    def next_of(self, title):
        self.ingest(memex=[memex(title)])
        return self.task("next", "--offer")

    def tick(self, status=0):
        self.task("next", "--context", "mobile", "--offer", "--push", status=status)
        path = self.fake / "sent"
        messages = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
        path.unlink(missing_ok=True)
        return messages


class QueueTest(TaskTest):
    def test_one_task_is_out_at_a_time_until_the_phone_has_none_left(self):
        self.ingest(
            memex=[memex("書く", context="pc"), memex("家賃", due=in_days(9)), memex("返信")],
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

    def test_the_nearest_deadline_comes_first_wherever_the_user_is(self):
        self.ingest(
            memex=[
                memex("読書", context="pc"),
                memex("水泳"),
                memex("様式", due=in_days(15)),
                memex("勤務表", due=in_days(9)),
                memex("来月", due=in_days(5), start_date=in_days(1)),
            ],
            mail=[mail("面談の件")],
            mail_active_keys=["mail:1"],
        )
        for title in ("勤務表", "様式", "面談の件", "読書", "水泳"):
            self.assertIn(title, self.task("next", "--context", "pc", "--offer"))
            self.task("done", "--no-flush")

    def test_an_unanswered_task_does_not_hold_back_a_deadline(self):
        self.ingest(memex=[memex("読書", context="pc")])
        self.assertIn("読書", self.task("next", "--context", "pc", "--offer"))
        number = str(self.listed("offered")["読書"]["id"])
        self.ingest(memex=[memex("読書", context="pc"), memex("勤務表", due=in_days(9))])
        self.assertIn("勤務表", self.tick()[0])
        self.assertEqual(self.tick(), [])
        self.assertIn("勤務表", self.task("done", number, "--next", "--no-flush"))
        self.assertEqual(list(self.listed("done")), ["読書"])

    def test_a_near_deadline_is_sent_until_it_is_answered_even_when_it_needs_the_pc(self):
        self.ingest(memex=[memex("発表", context="pc", due=in_days(3)), memex("水泳")])
        for _ in range(2):
            self.assertIn("発表", self.tick()[0])
        self.assertIn("水泳", self.task("snooze", "--to-pc", "--next", "--context", "mobile"))
        self.assertIn("発表", self.tick()[0])
        self.task("done", "--no-flush")
        self.assertIn("水泳", self.tick()[0])
        self.assertEqual(self.tick(), [])

    def test_a_task_whose_notification_failed_is_sent_by_the_next_run(self):
        self.ingest(memex=[memex("返信")])
        (self.fake / "offline").touch()
        self.assertEqual(self.tick(status=1), [])
        (self.fake / "offline").unlink()
        self.assertEqual(len(self.tick()), 1)
        self.assertEqual(self.tick(), [])

    def test_the_model_can_reserve_a_task_for_the_pc_and_its_failure_blocks_nothing(self):
        self.ingest(memex=[memex("返信")])
        self.answer("local", ANSWER % ("pc", "下書きを貼る"))
        self.assertEqual(self.tick(), [])
        self.assertIn("下書きを貼る", self.task("next", "--context", "pc"))
        self.ingest(memex=[memex("返信"), memex("電話")])
        self.answer("local", "{broken")
        self.assertEqual(len(self.tick()), 1)

    def test_the_second_model_answers_only_when_the_first_one_cannot(self):
        self.answer("opus", ANSWER % ("mobile", "予備の下書き"))
        self.answer("local", ANSWER % ("mobile", "手元の下書き"))
        self.ingest(memex=[memex("返信")])
        self.assertIn("手元の下書き", self.tick()[0])
        self.assertEqual([chat["model"] for chat in self.chats()], ["local"])

        self.answer("local", '```json\n{"context": "mobile", "urgency": "soon"}\n```')
        self.assertIn("予備の下書き", self.next_of("電話"))
        self.assertEqual([chat["model"] for chat in self.chats()], ["local", "opus"])

        self.desktop.unlink()
        self.assertIn("予備の下書き", self.next_of("予約"))
        self.assertEqual([chat["model"] for chat in self.chats()], ["opus"])

    def test_the_first_tasks_are_prepared_in_advance_and_wait_while_no_model_answers(self):
        self.ingest(memex=[memex(title) for title in ("返信", "電話", "予約", "確認")] + [memex("書く", context="pc")])
        self.task("prep", "--ahead", "2")
        self.assertEqual([chat["model"] for chat in self.chats()], ["local", "opus"])
        self.assertEqual(self.listed("ready"), {})

        self.answer("local", ANSWER % ("mobile", "下書き"))
        self.task("prep", "--ahead", "2")
        self.assertEqual(list(self.listed("ready")), ["返信", "電話"])
        self.chats()
        self.assertIn("下書き", self.task("next", "--offer"))
        self.assertEqual(self.chats(), [])

    def test_the_model_reads_a_mail_without_tools(self):
        self.ingest(mail=[mail("請求書", detail="Subject: 請求書\n\n5,000 円を 12 月 30 日までに")], mail_active_keys=["mail:1"])
        self.answer("local", ANSWER % ("mobile", "5,000 円を振り込む"))
        self.assertIn("5,000 円を振り込む", self.tick()[0])
        (chat,) = self.chats()
        self.assertIn("5,000 円を 12 月 30 日までに", chat["prompt"])
        self.assertNotIn("5,000 円", " ".join(chat["args"]))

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


    def test_a_queue_from_before_mail_keeps_its_tasks_and_takes_mail(self):
        path = self.root / "server" / "tasks.db"
        path.parent.mkdir()
        db = sqlite3.connect(path)
        self.addCleanup(db.close)
        db.executescript(TASKS_BEFORE_MAIL)
        db.row_factory = sqlite3.Row
        before = [dict(row) for row in db.execute("SELECT * FROM tasks ORDER BY id")]
        for _ in range(2):
            self.ingest(mail=[mail("見積もりの件")], mail_active_keys=["mail:1"])
        *kept, added = [dict(row) for row in db.execute("SELECT * FROM tasks ORDER BY id")]
        self.assertEqual(kept, [{**row, "detail": None} for row in before])
        self.assertEqual((added["id"], added["origin"], added["detail"]), (8, "mail", "Subject: 見積もりの件"))
        self.assertEqual(
            json.loads(self.task("pending-writebacks"))["writebacks"],
            [{"id": 5, "kind": "pinboard_remove", "payload": {"path": "/board/bill.png"}}],
        )
        self.assertEqual(db.execute("PRAGMA foreign_key_check").fetchall(), [])
        with self.assertRaises(sqlite3.IntegrityError):
            db.execute("UPDATE tasks SET status = 'offered' WHERE id = 8")

    def test_a_newer_mail_waits_until_the_user_has_answered_the_one_they_saw(self):
        self.ingest(mail=[mail("日程の件")], mail_active_keys=["mail:1"])
        self.assertIn("日程の件", self.tick()[0])
        newer = {"mail": [mail("Re: 日程の件", "2@example.org")], "mail_active_keys": ["mail:1"]}
        self.ingest(**newer)
        self.assertEqual(list(self.listed("offered")), ["日程の件"])
        self.task("done", "--no-flush")
        self.ingest(**newer)
        self.assertEqual(list(self.listed("inbox")), ["Re: 日程の件"])

    def test_a_newer_mail_waits_also_when_another_task_replaced_the_one_they_saw(self):
        self.ingest(mail=[mail("日程の件")], mail_active_keys=["mail:1"])
        self.tick()
        number = str(self.listed("offered")["日程の件"]["id"])
        self.ingest(memex=[memex("勤務表", due=in_days(9))])
        self.assertIn("勤務表", self.tick()[0])
        newer = {"mail": [mail("Re: 日程の件", "2@example.org")], "mail_active_keys": ["mail:1"]}
        self.ingest(**newer)
        self.task("done", number, "--no-flush")
        self.ingest(**newer)
        self.assertEqual(list(self.listed("inbox")), ["Re: 日程の件"])


class SyncTest(TaskTest):
    def note(self, name, text=None):
        path = self.vault / "LifeState" / name
        if text is not None:
            path.write_text(text)
        return path.read_text()

    def collect(self):
        self.run_tool("hermes-task-collect")

    def conflicts(self):
        return json.loads(self.task("list", "--json"))["conflicts"]

    def apply(self, *writebacks):
        path = self.root / "writebacks.json"
        path.write_text(json.dumps({"writebacks": [{"id": i, **w} for i, w in enumerate(writebacks)]}))
        out = self.run_tool("hermes-task-collect", "--no-sync", "--apply-writebacks-file", str(path))
        return [result["state"] for result in json.loads(out)["results"]]

    def test_an_answer_reaches_its_line_after_the_note_was_edited(self):
        self.note("Action/卒論.md", "# 卒論\n\n- [ ] 先生に返信 📅 2026-12-30\n- [ ] 図を描く\n")
        self.collect()
        self.note("Action/卒論.md", "# 卒論\n\n書き足した段落。\n\n\t- [/] 先生に返信  📅 2026-12-30  \r\n- [ ] 図を描く")
        number = str(self.listed()["先生に返信 📅 2026-12-30"]["id"])
        self.task("done", number)
        done = f"# 卒論\n\n書き足した段落。\n\n\t- [x] 先生に返信 📅 2026-12-30 ✅ {in_days(0)}\n- [ ] 図を描く"
        self.assertEqual(self.note("Action/卒論.md"), done)
        change = {"rel_path": THESIS, "raw_line": "先生に返信 📅 2026-12-30", "new_status": "x", "done_date": in_days(0)}
        self.assertEqual(self.apply({"kind": "memex_status", "payload": change}), ["applied"])
        self.assertEqual(self.note("Action/卒論.md"), done)

    def test_an_answer_never_touches_a_line_that_the_user_rewrote_or_repeated(self):
        self.note("Action/卒論.md", "- [ ] 先生に返信\n- [ ] 印刷\n- [ ] 印刷\n")
        self.collect()
        text = self.note("Action/卒論.md", "- [ ] 先生に電話\n- [ ] 印刷\n- [ ] 印刷\n")
        for title in ("先生に返信", "印刷"):
            self.task("done", str(self.listed()[title]["id"]))
        self.assertEqual(self.note("Action/卒論.md"), text)
        self.assertEqual(len(self.conflicts()), 2)
        self.assertEqual(set(self.listed("done")), {"先生に返信", "印刷"})
        self.assertIn("先生に電話", self.listed())

    def test_a_waiting_task_stays_the_same_task_while_its_line_changes(self):
        self.note("Action/卒論.md", "- [ ] 先生に返信 #生活 📅 2026-12-30\n")
        self.collect()
        number = self.listed()["先生に返信 #生活 📅 2026-12-30"]["id"]
        self.task("wait", str(number), "--reason", "日程待ち")
        self.assertEqual(self.note("Action/卒論.md"), "- [w] 先生に返信 (日程待ち) #生活 📅 2026-12-30\n")
        for line in (
            "- [ ] 先生に返信 (日程待ち) #生活 📅 2026-12-30\n",
            "- [w] 先生に返信 #生活 📅 2026-12-30\n",
            "- [ ] 先生に返信 #生活 📅 2026-12-30\n",
        ):
            self.note("Action/卒論.md", line)
            self.collect()
            (task,) = self.listed().values()
            self.assertEqual((task["id"], task["status"]), (number, "waiting" if "[w]" in line else "ready"))
        self.task("done", str(number))
        self.assertEqual(self.note("Action/卒論.md"), f"- [x] 先生に返信 #生活 📅 2026-12-30 ✅ {in_days(0)}\n")

    def test_answers_wait_for_the_workstation(self):
        self.note("Action/卒論.md", "- [ ] 先生に返信\n")
        card = self.board.parent / "bill.png"
        card.write_text("bill")
        self.board.write_text(json.dumps({"cards": [{"path": str(card)}, {"path": "/gone.png"}]}))
        self.collect()
        (self.fake / "asleep").touch()
        for task in self.listed().values():
            self.task("done", str(task["id"]))
        self.assertIn("[ ]", self.note("Action/卒論.md"))
        (self.fake / "asleep").unlink()
        self.collect()
        self.assertIn("[x]", self.note("Action/卒論.md"))
        self.assertEqual([c["path"] for c in json.loads(self.board.read_text())["cards"]], ["/gone.png"])
        self.assertEqual((self.listed(), self.conflicts()), ({}, []))

    def test_new_work_becomes_a_note_whose_steps_are_the_queued_tasks(self):
        self.task("add", "--title", "車をどうするか")
        source = str(self.listed()["車をどうするか"]["id"])
        car = ("--file", "LifeState/Action/車の引き継ぎ.md", "--title", "車の引き継ぎ")
        for _ in range(2):
            self.task("project", *car, "--step", "父に電話", "--step", "書類を集める", "--from-task", source)
        created = "# 車の引き継ぎ\n\n## タスク\n\n- [ ] 父に電話\n- [ ] 書類を集める\n"
        self.assertEqual(self.note("Action/車の引き継ぎ.md"), created)
        self.task("add", "--title", "名義を確認", "--due", "2026-12-30", "--memex-file", car[1])
        self.assertEqual(self.note("Action/車の引き継ぎ.md"), f"{created}- [ ] 名義を確認 📅 2026-12-30\n")
        self.collect()
        self.assertEqual(set(self.listed()), {"父に電話", "書類を集める", "名義を確認"})

    def test_a_task_is_appended_once_and_only_to_a_note_of_the_vault(self):
        def append(rel_path):
            return {"kind": "memex_append_task", "payload": {"rel_path": rel_path, "raw_line": "印刷"}}

        self.note("Action/卒論.md", "本人の文章")
        (self.root / "外.md").write_text("外\n")
        self.assertEqual(
            self.apply(append(THESIS), append(THESIS), append("../外.md"), append("LifeState/Action/無い.md")),
            ["applied", "applied", "conflict", "conflict"],
        )
        self.assertEqual(self.note("Action/卒論.md"), "本人の文章\n- [ ] 印刷\n")
        self.assertEqual((self.root / "外.md").read_text(), "外\n")

    def test_a_new_note_replaces_nothing_and_stays_inside_the_vault(self):
        def create(rel_path):
            return {"kind": "memex_create_note", "payload": {"rel_path": rel_path, "content": "# 新しい\n"}}

        self.note("Action/卒論.md", "本人の文章\n")
        fresh = "LifeState/Admin/新しい.md"
        outside = ("../外.md", "LifeState/Action/../../../外.md", "Home.md", "LifeState/Action/a.sh")
        self.assertEqual(
            self.apply(create(fresh), create(fresh), create(THESIS), *map(create, outside)),
            ["applied", "applied"] + ["conflict"] * 5,
        )
        self.assertEqual(self.note("Action/卒論.md"), "本人の文章\n")
        self.assertFalse((self.root / "外.md").exists())
        for path in outside:
            self.task("project", "--file", path, "--title", "x", "--step", "y", status=2)


class MailTest(TaskTest):
    def setUp(self):
        super().setUp()
        self.gloda = self.profile("used.default")

    def profile(self, name):
        path = self.root / "thunderbird" / name / "global-messages-db.sqlite"
        path.parent.mkdir(parents=True)
        db = sqlite3.connect(path, isolation_level=None)
        self.addCleanup(db.close)
        db.executescript(GLODA)
        db.executemany(
            "INSERT INTO folderLocations (folderURI, dirtyStatus, name, indexingPriority) VALUES ('', 0, ?, ?)",
            FOLDERS.items(),
        )
        return db

    def message(self, subject, folder="INBOX", *, thread=None, days_ago=1.0, author="先生 <sensei@example.org>",
                body="本文", attribute=None):
        thread = thread or self.gloda.execute("INSERT INTO conversations (subject) VALUES (?)", (subject,)).lastrowid
        number = self.gloda.execute(
            "INSERT INTO messages (folderID, conversationID, date, jsonAttributes) VALUES (NULL, ?, ?, '{}')",
            (thread, int((time.time() - days_ago * 86400) * 1_000_000)),
        ).lastrowid
        self.gloda.execute("UPDATE messages SET headerMessageID = ? WHERE id = ?", (f"{number}@example.org", number))
        self.gloda.execute(
            "INSERT INTO messagesText_content VALUES (?, ?, ?, '', ?, '')", (number, body, subject, author)
        )
        if attribute:
            self.gloda.execute("INSERT INTO messageAttributes VALUES (?, ?, ?, 1)", (thread, number, attribute))
        self.move(number, folder)
        return thread, number

    def move(self, number, folder):
        self.gloda.execute(
            "UPDATE messages SET folderID = (SELECT id FROM folderLocations WHERE name = ?) WHERE id = ?", (folder, number)
        )

    def collect(self):
        self.run_tool("hermes-task-collect")
        return {title.removeprefix("先生: "): task for title, task in self.listed().items()}

    def asked(self):
        path = self.fake / "asked"
        mails = [json.loads(line) for line in path.read_text().splitlines()]
        path.unlink()
        return [mail.partition("Subject: ")[2].partition("\n")[0] for mail in mails]

    def test_only_mail_that_may_need_something_becomes_a_task(self):
        self.message("日程の件", body="金曜までに\n\n\u200b\n返信をください")
        self.message("履修の案内", "要対応", attribute=MAILING_LIST)
        self.message("新製品の広告")
        self.message("前からある件", days_ago=8)
        self.message("PR", author="someone <notifications@github.com>")
        for folder in ("スカウト", "プロモ", "Archive", "Trash"):
            self.message(folder, folder)
        self.profile("installed.default-release")

        for _ in range(2):
            tasks = self.collect()
            self.assertEqual(set(tasks), {"日程の件", "履修の案内"})
        self.assertIn("金曜までに\n返信をください", tasks["日程の件"]["detail"])
        self.assertEqual(len(self.asked()), 3)

    def test_a_mail_task_closes_when_its_thread_is_answered_or_archived(self):
        sent, _ = self.message("送信済み")
        flagged, _ = self.message("返信の印")
        _, archived = self.message("片づけた")
        drafted, _ = self.message("下書きだけ")
        _, aged = self.message("古くなった")
        self.assertEqual(len(self.collect()), 5)

        self.message("Re: 送信済み", "Sent", thread=sent, days_ago=0)
        self.gloda.execute("""UPDATE messages SET jsonAttributes = '{"60": true}' WHERE conversationID = ?""", (flagged,))
        self.move(archived, "Archive")
        self.message("Re: 下書きだけ", "下書き", thread=drafted, days_ago=0, attribute=FROM_ME)
        self.gloda.execute("UPDATE messages SET date = date - 30 * 86400000000 WHERE id = ?", (aged,))
        self.assertEqual(set(self.collect()), {"下書きだけ", "古くなった"})

        self.message("Re: 下書きだけ", "Archive", thread=drafted, days_ago=0, attribute=FROM_ME)
        self.assertEqual(set(self.collect()), {"古くなった"})

    def test_an_answered_mail_returns_only_with_a_newer_message(self):
        done, _ = self.message("日程の件")
        dismissed, _ = self.message("お知らせ")
        tasks = self.collect()
        self.task("done", str(tasks["日程の件"]["id"]))
        self.task("dismiss", str(tasks["お知らせ"]["id"]))
        self.assertEqual(self.collect(), {})

        _, newer = self.message("Re: 日程の件", thread=done, days_ago=0.5)
        reopened = self.collect()
        self.assertEqual(list(reopened), ["Re: 日程の件"])
        self.assertEqual(reopened["Re: 日程の件"]["id"], tasks["日程の件"]["id"])

        self.task("done", str(tasks["日程の件"]["id"]))
        self.move(newer, "Archive")
        self.assertEqual(self.collect(), {})

    def test_a_mail_that_could_not_be_classified_is_tried_again(self):
        self.message("日程の件")
        (self.fake / "no-verdict").touch()
        self.assertEqual(self.collect(), {})
        (self.fake / "no-verdict").unlink()
        self.assertEqual(set(self.collect()), {"日程の件"})

    def test_a_failed_classification_ends_the_requests_of_a_run_and_closes_nothing(self):
        opened, _ = self.message("開いている件", days_ago=4)
        self.collect()
        self.message("判定済みの件", days_ago=3)
        self.run_tool("hermes-task-collect", "--no-sync")
        self.asked()

        self.message("Re: 開いている件", thread=opened, days_ago=2)
        self.message("新しい件")
        (self.fake / "no-verdict").touch()
        self.assertEqual(set(self.collect()), {"開いている件", "判定済みの件"})
        self.assertEqual(self.asked(), ["新しい件"])

        (self.fake / "no-verdict").unlink()
        self.assertEqual(set(self.collect()), {"Re: 開いている件", "判定済みの件", "新しい件"})
        self.assertEqual(len(self.asked()), 2)

    def test_a_run_classifies_the_newest_15_mails_and_leaves_the_rest_to_the_next(self):
        for hours in (*range(0, 17, 2), *range(1, 17, 2)):
            self.message(f"{hours} 時間前", days_ago=hours / 24)
        self.message("PR", days_ago=0, author="someone <notifications@github.com>")

        self.assertEqual(set(self.collect()), {f"{hours} 時間前" for hours in range(15)})
        self.assertEqual(len(self.asked()), 15)
        self.assertEqual(set(self.collect()), {f"{hours} 時間前" for hours in range(17)})
        self.assertEqual(len(self.asked()), 2)

    def test_an_index_that_cannot_be_read_closes_nothing_and_does_not_stop_the_sync(self):
        self.message("日程の件")
        self.collect()
        (self.vault / THESIS).write_text("- [ ] 図を描く\n")
        self.gloda.execute("ALTER TABLE messages RENAME COLUMN date TO sentAt")
        self.assertEqual(set(self.collect()), {"日程の件", "図を描く"})
        self.gloda.execute("DELETE FROM messages")
        self.assertEqual(set(self.collect()), {"日程の件", "図を描く"})

    def test_the_mail_is_read_while_thunderbird_holds_the_index_but_not_during_a_write(self):
        self.gloda.execute("PRAGMA locking_mode = EXCLUSIVE")
        self.message("日程の件")
        self.assertEqual(set(self.collect()), {"日程の件"})
        self.gloda.execute("PRAGMA cache_size = 1")
        self.gloda.execute("BEGIN")
        for _ in range(50):
            self.message("書きかけ", body="本文" * 5000)
        self.assertEqual(set(self.collect()), {"日程の件"})
        self.gloda.execute("ROLLBACK")


if __name__ == "__main__":
    unittest.main()
