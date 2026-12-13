import importlib.util
import json
import os
import pathlib
import socket
import stat
import tempfile
import threading
import time
import unittest
from unittest import mock

SCRIPT_PATH = pathlib.Path(
    os.environ.get(
        "NIRI_SESSION_RESTORE_SCRIPT",
        str(pathlib.Path(__file__).resolve().parent.parent / "modules/home-manager/gui/niri/session-restore.py"),
    )
)
SPEC = importlib.util.spec_from_file_location("niri_session_restore", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)

DELL = {"make": "Dell Inc.", "model": "U2723QE", "serial": "ABC123"}
BOE = {"make": "BOE", "model": "NE135A1M", "serial": None}
SKIP = ["discord", "thunderbird", "org.quickshell", "draft", "slack"]


def ws(wid):
    return ("ws", wid)


def ov(output):
    return ("overlay", output)


class FakeNiri:
    """Niri のレイアウトを、置き場所（ワークスペースかモニターのオーバーレイ）ごとの列と浮動ウィンドウで持つ。"""

    def __init__(self, outputs, workspaces):
        self.outputs = outputs
        self.workspaces = [
            {"id": i, "idx": idx, "name": name, "output": out, "is_active": idx == 1, "is_focused": False,
             "is_urgent": False, "active_window_id": None}
            for i, (out, idx, name) in enumerate(workspaces, start=1)
        ]
        self.places = {ov(name): {"columns": [], "floating": {}} for name in outputs}
        self.places.update({ws(w["id"]): {"columns": [], "floating": {}} for w in self.workspaces})
        self.apps = {}
        self.heights = {}
        self.float_pos = {}
        self.focused = None
        self.overlay_open = False
        self.actions = []
        self.spawn_opens = {}
        self.lock = threading.RLock()
        self.subscribers = []
        self.next_id = 1
        self.disabled = set()
        self.home = {}

    # --- 状態の組み立て ---

    def new_id(self, app_id, title):
        wid = self.next_id
        self.next_id += 1
        self.apps[wid] = (app_id, title)
        return wid

    def add_column(self, place, apps, width=800, display="Normal"):
        ids = [self.new_id(a, t) for a, t in apps]
        self.places[place]["columns"].append({"ids": ids, "width": width, "display": display})
        return ids

    def add_floating(self, place, app_id, title=None, size=(400, 300), pos=(10.0, 20.0)):
        wid = self.new_id(app_id, title)
        self.places[place]["floating"][wid] = list(size)
        self.float_pos[wid] = [float(pos[0]), float(pos[1])]
        return wid

    def broadcast(self, event):
        for conn in list(self.subscribers):
            try:
                conn.sendall((json.dumps(event) + "\n").encode())
            except OSError:
                self.subscribers.remove(conn)

    def open_window(self, place, app_id, title=None):
        with self.lock:
            [wid] = self.add_column(place, [(app_id, title)])
            self.broadcast({"WindowOpenedOrChanged": {"window": self.window(wid)}})
        return wid

    def open_floating(self, place, app_id, title=None, size=(300, 350)):
        with self.lock:
            wid = self.add_floating(place, app_id, title, size=size)
            self.broadcast({"WindowOpenedOrChanged": {"window": self.window(wid)}})
        return wid

    def disable_output(self, name):
        """Niri がモニターを外すときと同じく、ワークスペースを残りのモニターへ移し、オーバーレイを1列ずつ末尾へ寄せる。"""
        with self.lock:
            self.disabled.add(name)
            dest = next(n for n in self.outputs if n not in self.disabled)
            last = max(w["idx"] for w in self.workspaces if w["output"] == dest)
            for w in self.workspaces:
                if w["output"] == name:
                    self.home[w["id"]] = (name, w["idx"])
                    last += 1
                    w["output"], w["idx"] = dest, last
            src, dst = self.places[ov(name)], self.places[ov(dest)]
            for col in src["columns"]:
                dst["columns"] += [{"ids": [wid], "width": col["width"], "display": "Normal"} for wid in col["ids"]]
            dst["floating"].update(src["floating"])
            src["columns"], src["floating"] = [], {}
            self.broadcast_layout()

    def enable_output(self, name):
        """ワークスペースは元のモニターへ戻り、オーバーレイは戻らない。"""
        with self.lock:
            self.disabled.discard(name)
            for w in self.workspaces:
                if self.home.get(w["id"], (None,))[0] == name:
                    w["output"], w["idx"] = self.home.pop(w["id"])
            self.broadcast_layout()

    def broadcast_layout(self):
        self.broadcast({"WorkspacesChanged": {"workspaces": self.workspaces}})
        self.broadcast({"WindowsChanged": {"windows": self.all_windows()}})

    def close_window(self, wid):
        with self.lock:
            place, ci, _ = self.locate(wid)
            self.take(wid)
            del self.apps[wid]
            self.broadcast({"WindowClosed": {"id": wid}})

    # --- 問い合わせ ---

    def locate(self, wid):
        for key, place in self.places.items():
            for ci, col in enumerate(place["columns"]):
                if wid in col["ids"]:
                    return key, ci, col["ids"].index(wid)
            if wid in place["floating"]:
                return key, None, None
        raise KeyError(wid)

    def window(self, wid):
        app_id, title = self.apps[wid]
        key, ci, row = self.locate(wid)
        if ci is None:
            w, h = self.places[key]["floating"][wid]
            pos = self.float_pos.get(wid, [0.0, 0.0])
            layout = {"pos_in_scrolling_layout": None, "tile_size": [w + 4.0, h + 4.0], "window_size": [w, h],
                      "window_offset_in_tile": [2.0, 2.0], "tile_pos_in_workspace_view": list(pos),
                      "column_display": None}
        else:
            col = self.places[key]["columns"][ci]
            h = self.heights.get(wid, 1000)
            layout = {"pos_in_scrolling_layout": [ci + 1, row + 1], "tile_size": [col["width"] + 4.0, h + 4.0],
                      "window_size": [col["width"], h], "window_offset_in_tile": [2.0, 2.0],
                      "tile_pos_in_workspace_view": None, "column_display": col["display"]}
        overlay = key[0] == "overlay"
        return {
            "id": wid, "app_id": app_id, "title": title, "pid": None, "is_floating": ci is None,
            "is_focused": wid == self.focused, "is_urgent": False, "focus_timestamp": None,
            "is_in_overlay": overlay, "overlay_output": key[1] if overlay else None,
            "workspace_id": None if overlay else key[1], "layout": layout,
        }

    def all_windows(self):
        return [self.window(wid) for wid in sorted(self.apps)]

    def outputs_reply(self):
        return {
            name: dict(info, name=name, modes=[], current_mode=None if name in self.disabled else 0, logical=None)
            for name, info in self.outputs.items()
        }

    def layout(self, place):
        """テストで見比べる形: 列ごとの (app_id, ...) と表示方法と幅、浮動ウィンドウの app_id。"""
        p = self.places[place]
        return (
            [(tuple(self.apps[w][0] for w in c["ids"]), c["display"], c["width"]) for c in p["columns"]],
            sorted(self.apps[w][0] for w in p["floating"]),
        )

    # --- 操作 ---

    def focused_column(self):
        key, ci, _ = self.locate(self.focused)
        return self.places[key]["columns"], ci

    def take(self, wid):
        key, ci, _ = self.locate(wid)
        place = self.places[key]
        if ci is None:
            return key, place["floating"].pop(wid)
        col = place["columns"][ci]
        col["ids"].remove(wid)
        if not col["ids"]:
            del place["columns"][ci]
        return key, col["width"]

    def put(self, wid, key, size):
        if isinstance(size, list):
            self.places[key]["floating"][wid] = size
        else:
            self.places[key]["columns"].append({"ids": [wid], "width": size, "display": "Normal"})

    def ws_on(self, output, idx=None, name=None):
        for w in self.workspaces:
            if (name is not None and w["name"] == name) or (name is None and w["output"] == output and w["idx"] == idx):
                return w
        raise AssertionError(f"no workspace {output} {idx} {name}")

    def output_of(self, key):
        if key[0] == "overlay":
            return key[1]
        return next(w["output"] for w in self.workspaces if w["id"] == key[1])

    def act(self, name, f):
        self.actions.append((name, f))
        if name == "FocusWindow":
            self.focused = f["id"]
            self.overlay_open = self.locate(f["id"])[0][0] == "overlay"
        elif name == "CloseOverlay":
            self.overlay_open = False
        elif name == "OpenOverlay":
            self.overlay_open = True
        elif name == "Spawn":
            app_id = f["command"][0]
            if app_id in self.spawn_opens:
                threading.Timer(0.05, self.open_window, args=(self.spawn_opens[app_id], app_id)).start()
        elif name == "MoveColumnToIndex":
            cols, ci = self.focused_column()
            col = cols.pop(ci)
            cols.insert(min(f["index"], len(cols) + 1) - 1, col)
        elif name == "ConsumeWindowIntoColumn":
            cols, ci = self.focused_column()
            if ci + 1 < len(cols):
                right = cols[ci + 1]
                cols[ci]["ids"].append(right["ids"].pop(0))
                if not right["ids"]:
                    del cols[ci + 1]
        elif name == "MoveWindowUp":
            cols, ci = self.focused_column()
            ids = cols[ci]["ids"]
            row = ids.index(self.focused)
            if row > 0:
                ids[row - 1], ids[row] = ids[row], ids[row - 1]
        elif name == "ExpelWindowFromColumn":
            cols, ci = self.focused_column()
            if len(cols[ci]["ids"]) > 1:
                wid = cols[ci]["ids"].pop()
                cols.insert(ci + 1, {"ids": [wid], "width": cols[ci]["width"], "display": "Normal"})
        elif name == "SetColumnDisplay":
            cols, ci = self.focused_column()
            cols[ci]["display"] = f["display"]
        elif name == "SetColumnWidth":
            cols, ci = self.focused_column()
            cols[ci]["width"] = f["change"]["SetFixed"]
        elif name in ("SetWindowWidth", "SetWindowHeight"):
            key, ci, _ = self.locate(f["id"])
            value = f["change"]["SetFixed"]
            if ci is None:
                self.places[key]["floating"][f["id"]][0 if name == "SetWindowWidth" else 1] = value
            elif name == "SetWindowHeight":
                self.heights[f["id"]] = value
            else:
                self.places[key]["columns"][ci]["width"] = value
        elif name == "MoveWindowToMonitor":
            key, size = self.take(f["id"])
            dest = ov(f["output"]) if key[0] == "overlay" else ws(self.ws_on(f["output"], idx=1)["id"])
            self.put(f["id"], dest, size)
        elif name == "MoveWindowToWorkspace":
            # Niri はオーバーレイが開いている間、この操作を無視する。
            if self.overlay_open:
                return
            ref = f["reference"]
            key = self.locate(f["window_id"])[0]
            target = self.ws_on(self.output_of(key), idx=ref.get("Index"), name=ref.get("Name"))
            _, size = self.take(f["window_id"])
            self.put(f["window_id"], ws(target["id"]), size)
        elif name == "MoveWindowToFloating":
            key, width = self.take(f["id"])
            self.places[key]["floating"][f["id"]] = [width, self.heights.pop(f["id"], 1000)]
            self.float_pos.setdefault(f["id"], [0.0, 0.0])
        elif name == "MoveFloatingWindow":
            pos = self.float_pos.setdefault(f["id"], [0.0, 0.0])
            if "SetFixed" in f["x"]:
                pos[0] = float(f["x"]["SetFixed"])
            if "SetFixed" in f["y"]:
                pos[1] = float(f["y"]["SetFixed"])
        elif name == "MoveWindowToTiling":
            key, size = self.take(f["id"])
            self.float_pos.pop(f["id"], None)
            self.put(f["id"], key, size[0])
        else:
            raise AssertionError(f"unexpected action {name}")

    def handle(self, req):
        with self.lock:
            if req == "Outputs":
                return {"Ok": {"Outputs": self.outputs_reply()}}
            if req == "Workspaces":
                return {"Ok": {"Workspaces": self.workspaces}}
            if req == "Windows":
                return {"Ok": {"Windows": self.all_windows()}}
            if req == "OverlayState":
                return {"Ok": {"OverlayState": {"open": self.overlay_open}}}
            if isinstance(req, dict) and "Action" in req:
                [(name, fields)] = req["Action"].items()
                self.act(name, fields)
                if name not in ("FocusWindow", "Spawn", "CloseOverlay", "OpenOverlay"):
                    self.broadcast({"WindowLayoutsChanged": {"changes": []}})
                return {"Ok": "Handled"}
        return {"Err": f"unsupported request {req!r}"}


class FakeNiriServer:
    def __init__(self, niri, path):
        self.niri = niri
        self.path = path
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(path)
        self.sock.listen()
        self.subscribed = threading.Event()
        self.subscriptions = 0
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=self.client, args=(conn,), daemon=True).start()

    def client(self, conn):
        reader = conn.makefile("r", encoding="utf-8")
        try:
            for line in reader:
                req = json.loads(line)
                if req == "EventStream":
                    with self.niri.lock:
                        # 待ち合わせがすぐ終わるとクライアントが先に閉じて送信が失敗するので、送る前に数える。
                        self.subscriptions += 1
                        conn.sendall(b'{"Ok":"Handled"}\n')
                        conn.sendall((json.dumps({"WorkspacesChanged": {"workspaces": self.niri.workspaces}}) + "\n").encode())
                        conn.sendall((json.dumps({"WindowsChanged": {"windows": self.niri.all_windows()}}) + "\n").encode())
                        self.niri.subscribers.append(conn)
                    self.subscribed.set()
                    continue
                conn.sendall((json.dumps(self.niri.handle(req)) + "\n").encode())
        except OSError:
            pass
        reader.close()
        conn.close()

    def drop_streams(self):
        with self.niri.lock:
            for conn in self.niri.subscribers:
                conn.shutdown(socket.SHUT_RDWR)
            self.niri.subscribers.clear()

    def close(self):
        self.sock.close()
        self.drop_streams()


class Env:
    def __init__(self, niri):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        self.server = FakeNiriServer(niri, str(self.root / "niri.sock"))
        self.state = self.root / "state" / "niri-session" / "session.json"
        self.config = self.root / "config.json"
        self.config.write_text(json.dumps({"skip_spawn_apps": SKIP}), encoding="utf-8")
        self.apps = self.root / "data" / "applications"
        self.apps.mkdir(parents=True)
        for app_id in ("firefox", "kitty", "discord"):
            self.desktop(f"{app_id}.desktop", f"Exec={app_id} %U\n")

    def desktop(self, name, body):
        (self.apps / name).write_text("[Desktop Entry]\nType=Application\nName=x\n" + body, encoding="utf-8")

    def env(self):
        return {
            "NIRI_SOCKET": self.server.path,
            "XDG_STATE_HOME": str(self.root / "state"),
            "XDG_DATA_HOME": str(self.root / "data"),
            "XDG_DATA_DIRS": str(self.root / "none"),
        }

    def run(self, *args):
        with mock.patch.dict(os.environ, self.env()):
            return MOD.main(["niri-session-restore", "--config", str(self.config), *args])

    def saved(self):
        return json.loads(self.state.read_text(encoding="utf-8"))

    def write_state(self, *topologies):
        self.write_raw({"version": 2, "topologies": [{"outputs": t} for t in topologies]})

    def write_raw(self, data):
        self.state.parent.mkdir(parents=True, exist_ok=True)
        self.state.write_text(json.dumps(data), encoding="utf-8")

    def topology(self, *connectors):
        """保存した記録のうち、指定したコネクタのモニターだけでできた構成の outputs。"""
        for t in self.saved()["topologies"]:
            if sorted(e["connector"] for e in t["outputs"]) == sorted(connectors):
                return t["outputs"]
        return None

    def close(self):
        self.server.close()
        self.tmp.cleanup()


def two_monitor_niri():
    niri = FakeNiri({"DP-1": DELL, "eDP-1": BOE}, [("DP-1", 1, None), ("DP-1", 2, "chat"), ("eDP-1", 1, None)])
    hub = niri.add_column(ov("DP-1"), [("org.quickshell", "Hub")], width=880)
    niri.heights[hub[0]] = 620
    niri.add_column(ov("DP-1"), [("thunderbird", "Inbox"), ("discord", "Discord")], width=1200, display="Tabbed")
    stack = niri.add_column(ov("DP-1"), [("draft", "draft.md"), ("slack", "Slack")], width=700)
    niri.heights[stack[0]] = 400
    niri.heights[stack[1]] = 600
    niri.add_floating(ov("DP-1"), "ng-pin-edit", "pin", size=(500, 320), pos=(50.0, 516.0))
    niri.add_column(ov("eDP-1"), [("twindesk", "TwinDesk")], width=900)
    niri.add_column(ws(1), [("firefox", "Mozilla Firefox")], width=1100)
    niri.add_column(ws(1), [("kitty", "a"), ("kitty", "b")], width=600, display="Tabbed")
    vstack = niri.add_column(ws(2), [("firefox", "docs"), ("kitty", "c")], width=900)
    niri.heights[vstack[0]] = 300
    niri.heights[vstack[1]] = 700
    niri.add_floating(ws(2), "discord", "Discord", size=(640, 480), pos=(120.0, 80.0))
    niri.add_column(ws(3), [("kitty", "laptop")], width=500)
    return niri


EXPECTED_DP1 = {
    **DELL,
    "connector": "DP-1",
    "normal_workspaces": [
        {"idx": 1, "name": None, "columns": [
            {"display": "normal", "width": 1100, "windows": [{"app_id": "firefox", "launch_command": ["firefox"], "height": 1000}]},
            {"display": "tabbed", "width": 600, "windows": [
                {"app_id": "kitty", "launch_command": ["kitty"], "height": 1000},
                {"app_id": "kitty", "launch_command": ["kitty"], "height": 1000},
            ]},
        ], "floating": []},
        {"idx": 2, "name": "chat", "columns": [
            {"display": "normal", "width": 900, "windows": [
                {"app_id": "firefox", "launch_command": ["firefox"], "height": 300},
                {"app_id": "kitty", "launch_command": ["kitty"], "height": 700},
            ]},
        ], "floating": [{"app_id": "discord", "width": 640, "height": 480, "x": 120.0, "y": 80.0}]},
    ],
    "overlay": {
        "columns": [
            {"display": "normal", "width": 880, "windows": [{"app_id": "org.quickshell", "title": "Hub", "height": 620}]},
            {"display": "tabbed", "width": 1200, "windows": [
                {"app_id": "thunderbird", "height": 1000},
                {"app_id": "discord", "height": 1000},
            ]},
            {"display": "normal", "width": 700, "windows": [
                {"app_id": "draft", "height": 400},
                {"app_id": "slack", "height": 600},
            ]},
        ],
        "floating": [{"app_id": "ng-pin-edit", "width": 500, "height": 320, "x": 50.0, "y": 516.0}],
    },
}
EXPECTED_EDP1 = {
    **BOE,
    "connector": "eDP-1",
    "normal_workspaces": [
        {"idx": 1, "name": None, "columns": [
            {"display": "normal", "width": 500, "windows": [{"app_id": "kitty", "launch_command": ["kitty"], "height": 1000}]},
        ], "floating": []},
    ],
    "overlay": {"columns": [{"display": "normal", "width": 900, "windows": [{"app_id": "twindesk", "height": 1000}]}], "floating": []},
}

SINGLE_DP1 = {
    **EXPECTED_DP1,
    "overlay": {
        "columns": [
            EXPECTED_DP1["overlay"]["columns"][0],
            {"display": "normal", "width": 900, "windows": [{"app_id": "twindesk", "height": 1000}]},
            *EXPECTED_DP1["overlay"]["columns"][1:],
        ],
        "floating": EXPECTED_DP1["overlay"]["floating"],
    },
}
DUAL_DP1_OVERLAY = (
    [
        (("org.quickshell",), "Normal", 880),
        (("thunderbird", "discord"), "Tabbed", 1200),
        (("draft", "slack"), "Normal", 700),
    ],
    ["ng-pin-edit"],
)
SINGLE_DP1_OVERLAY = (
    [
        (("org.quickshell",), "Normal", 880),
        (("twindesk",), "Normal", 900),
        (("thunderbird", "discord"), "Tabbed", 1200),
        (("draft", "slack"), "Normal", 700),
    ],
    ["ng-pin-edit"],
)
EDP1_OVERLAY = ([(("twindesk",), "Normal", 900)], [])


def wait_until(predicate, timeout=5):
    deadline = time.monotonic() + timeout
    while not predicate() and time.monotonic() < deadline:
        time.sleep(0.02)
    return predicate()


class DesktopEntryTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.user = pathlib.Path(self.tmp.name) / "user"
        self.system = pathlib.Path(self.tmp.name) / "system"
        self.user.mkdir()
        self.system.mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def entry(self, base, name, body):
        (base / name).write_text("[Desktop Entry]\nType=Application\nName=x\n" + body, encoding="utf-8")

    def command(self, app_id):
        return MOD.DesktopIndex([self.user, self.system]).command(app_id)

    def test_exec_field_codes_are_stripped(self):
        self.entry(self.system, "org.gnome.Nautilus.desktop", 'Exec=nautilus --new-window %U --icon=%i "%f" %c %k %%x\n')
        self.assertEqual(self.command("org.gnome.Nautilus"), ["nautilus", "--new-window", "--icon=", "%x"])

    def test_terminal_entries_run_through_xdg_terminal_exec(self):
        self.entry(self.system, "btop.desktop", "Exec=btop\nTerminal=true\n")
        self.assertEqual(self.command("btop"), ["xdg-terminal-exec", "btop"])

    def test_case_insensitive_name_and_startup_wm_class_match(self):
        self.entry(self.system, "Slack.desktop", "Exec=slack -s %U\n")
        self.entry(self.system, "code.desktop", "Exec=code %F\nStartupWMClass=Code\n")
        self.assertEqual(self.command("slack"), ["slack", "-s"])
        self.assertEqual(self.command("Code"), ["code"])

    def test_user_entry_shadows_system_entry(self):
        self.entry(self.user, "firefox.desktop", "Exec=firefox --wayland\n")
        self.entry(self.system, "firefox.desktop", "Exec=firefox\n")
        self.assertEqual(self.command("firefox"), ["firefox", "--wayland"])

    def test_no_display_entry_is_used_only_without_another_match(self):
        self.entry(self.system, "foo.desktop", "Exec=foo-hidden\nNoDisplay=true\n")
        self.assertEqual(self.command("foo"), ["foo-hidden"])
        self.entry(self.system, "bar-app.desktop", "Exec=foo-visible\nStartupWMClass=foo\n")
        self.assertEqual(self.command("foo"), ["foo-visible"])

    def test_unknown_app_has_no_command(self):
        self.assertIsNone(self.command("nothing"))


class SaveTest(unittest.TestCase):
    def setUp(self):
        self.niri = two_monitor_niri()
        self.env = Env(self.niri)

    def tearDown(self):
        self.env.close()

    def test_save_records_normal_workspaces_and_overlay_per_monitor(self):
        self.assertEqual(self.env.run("save"), 0)
        self.assertEqual(self.env.saved(), {"version": 2, "topologies": [{"outputs": [EXPECTED_EDP1, EXPECTED_DP1]}]})
        self.assertEqual(stat.S_IMODE(self.env.state.stat().st_mode), 0o600)

    def test_save_replaces_only_the_current_monitor_set(self):
        other = {"make": "LG", "model": "27GL850", "serial": "X1", "connector": "HDMI-A-1",
                 "normal_workspaces": [], "overlay": {"columns": [], "floating": []}}
        stale = [dict(EXPECTED_EDP1, normal_workspaces=[]), dict(EXPECTED_DP1, normal_workspaces=[], connector="DP-3")]
        self.env.write_state([other], stale)
        self.assertEqual(self.env.run("save"), 0)
        self.assertEqual(self.env.saved()["topologies"], [{"outputs": [EXPECTED_EDP1, EXPECTED_DP1]}, {"outputs": [other]}])

    def test_each_monitor_set_keeps_its_own_overlay(self):
        self.assertEqual(self.env.run("save"), 0)
        self.niri.disable_output("eDP-1")
        self.assertEqual(self.env.run("save"), 0)
        self.assertEqual(self.env.topology("DP-1", "eDP-1"), [EXPECTED_EDP1, EXPECTED_DP1])
        [single] = self.env.topology("DP-1")
        self.assertEqual(single["overlay"]["columns"][-1]["windows"], [{"app_id": "twindesk", "height": 1000}])

    def test_disabled_monitor_is_not_saved(self):
        self.niri.disabled.add("eDP-1")
        self.assertEqual(self.env.run("save"), 0)
        self.assertEqual(self.env.saved()["topologies"], [{"outputs": [EXPECTED_DP1]}])

    def test_v1_state_becomes_the_monitor_set_that_had_windows(self):
        empty = dict(EXPECTED_EDP1, connector="HDMI-A-1", make="LG", normal_workspaces=[],
                     overlay={"columns": [], "floating": []})
        self.env.write_raw({"version": 1, "outputs": [EXPECTED_DP1, empty, EXPECTED_EDP1]})
        self.assertEqual(MOD.load_state(self.env.state), {"version": 2, "topologies": [{"outputs": [EXPECTED_DP1, EXPECTED_EDP1]}]})

    def test_save_with_zero_windows_keeps_previous_file(self):
        self.env.write_state([EXPECTED_DP1])
        before = self.env.state.read_text(encoding="utf-8")
        for wid in list(self.niri.apps):
            self.niri.close_window(wid)
        self.assertEqual(self.env.run("save"), 0)
        self.assertEqual(self.env.state.read_text(encoding="utf-8"), before)

    def test_state_path_override(self):
        custom = self.env.root / "custom.json"
        self.assertEqual(self.env.run("save", "--state", str(custom)), 0)
        self.assertTrue(custom.is_file())
        self.assertFalse(self.env.state.exists())


def scrambled_niri():
    """two_monitor_niri と同じウィンドウを、モニター、ワークスペース、列、浮動を崩して並べたもの。"""
    niri = FakeNiri({"DP-1": DELL, "eDP-1": BOE}, [("DP-1", 1, None), ("DP-1", 2, "chat"), ("eDP-1", 1, None)])
    niri.add_column(ov("eDP-1"), [("draft", "draft.md"), ("org.quickshell", "Hub")], width=500)
    niri.add_column(ov("DP-1"), [("twindesk", "TwinDesk")], width=400)
    niri.add_floating(ov("DP-1"), "slack", "Slack")
    niri.add_column(ov("DP-1"), [("discord", "Discord")], width=300)
    niri.add_column(ov("DP-1"), [("ng-pin-edit", "pin")], width=300)
    niri.add_column(ov("eDP-1"), [("thunderbird", "Inbox")], width=300)
    niri.add_column(ws(3), [("kitty", "a"), ("firefox", "x")], width=300)
    niri.add_floating(ws(1), "discord", "Discord")
    return niri


class RestoreTest(unittest.TestCase):
    def setUp(self):
        self.niri = scrambled_niri()
        self.env = Env(self.niri)
        self.env.write_state([EXPECTED_DP1, EXPECTED_EDP1])
        self.niri.spawn_opens = {"firefox": ws(3), "kitty": ws(3)}

    def tearDown(self):
        self.env.close()

    def spawned(self):
        return [f["command"] for name, f in self.niri.actions if name == "Spawn"]

    def test_restore_spawns_missing_normal_apps_and_rebuilds_every_place(self):
        self.assertEqual(self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1"), 0)
        # 保存は firefox 2、kitty 4。開いていたのは各 1 なので、足りない分だけ起動する。
        self.assertEqual(sorted(map(tuple, self.spawned())), [("firefox",)] + [("kitty",)] * 3)
        self.assertEqual(self.niri.layout(ws(1)), (
            [(("firefox",), "Normal", 1100), (("kitty", "kitty"), "Tabbed", 600)],
            [],
        ))
        self.assertEqual(self.niri.layout(ws(2)), ([(("firefox", "kitty"), "Normal", 900)], ["discord"]))
        self.assertEqual(self.niri.layout(ws(3)), ([(("kitty",), "Normal", 500)], []))
        stack = self.niri.places[ws(2)]["columns"][0]["ids"]
        self.assertEqual([self.niri.heights[w] for w in stack], [300, 700])
        self.assertEqual(list(self.niri.places[ws(2)]["floating"].values()), [[640, 480]])
        ws2_float_id = next(iter(self.niri.places[ws(2)]["floating"]))
        self.assertEqual(self.niri.float_pos[ws2_float_id], [120.0, 80.0])
        self.assertEqual(self.niri.layout(ov("DP-1")), (
            [
                (("org.quickshell",), "Normal", 880),
                (("thunderbird", "discord"), "Tabbed", 1200),
                (("draft", "slack"), "Normal", 700),
            ],
            ["ng-pin-edit"],
        ))
        hub_id = self.niri.places[ov("DP-1")]["columns"][0]["ids"][0]
        self.assertEqual(self.niri.heights[hub_id], 620)
        ov_float_id = next(iter(self.niri.places[ov("DP-1")]["floating"]))
        self.assertEqual(self.niri.float_pos[ov_float_id], [50.0, 516.0])
        self.assertEqual(self.niri.layout(ov("eDP-1")), ([(("twindesk",), "Normal", 900)], []))
        overlay_stack = self.niri.places[ov("DP-1")]["columns"][2]["ids"]
        self.assertEqual([self.niri.heights[w] for w in overlay_stack], [400, 600])
        self.assertFalse(self.niri.overlay_open)
        self.assertEqual(self.niri.actions[-1], ("CloseOverlay", {}))

    def test_skipped_and_overlay_apps_are_never_spawned(self):
        self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1")
        names = {c[0] for c in self.spawned()}
        self.assertTrue(names.isdisjoint(set(SKIP) | {"twindesk", "ng-pin-edit"}))

    def test_open_overlay_ends_focused_on_hub(self):
        self.niri.overlay_open = True
        self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1")
        hub = next(w for w, (a, t) in self.niri.apps.items() if t == "Hub")
        self.assertTrue(self.niri.overlay_open)
        self.assertEqual(self.niri.actions[-1], ("FocusWindow", {"id": hub}))
        self.assertEqual(self.niri.layout(ws(2)), ([(("firefox", "kitty"), "Normal", 900)], ["discord"]))

    def test_restore_is_idempotent(self):
        self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1")
        first = {k: self.niri.layout(k) for k in self.niri.places}
        self.niri.actions.clear()
        self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1")
        self.assertEqual({k: self.niri.layout(k) for k in self.niri.places}, first)
        self.assertEqual(self.spawned(), [])

    def test_restore_without_matching_monitor_does_nothing(self):
        self.niri.outputs = {"DP-1": {"make": "LG", "model": "X", "serial": "1"}, "eDP-1": {"make": "LG", "model": "Y", "serial": "2"}}
        self.assertEqual(self.env.run("restore"), 0)
        self.assertEqual(self.niri.actions, [])

    def test_v1_state_restores_the_monitors_that_had_windows(self):
        empty = dict(EXPECTED_EDP1, connector="HDMI-A-1", make="LG", normal_workspaces=[],
                     overlay={"columns": [], "floating": []})
        self.env.write_raw({"version": 1, "outputs": [EXPECTED_DP1, empty, EXPECTED_EDP1]})
        self.assertEqual(self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1"), 0)
        self.assertEqual(self.niri.layout(ov("DP-1")), DUAL_DP1_OVERLAY)
        self.assertEqual(self.niri.layout(ov("eDP-1")), EDP1_OVERLAY)
        self.assertEqual(self.niri.layout(ws(2)), ([(("firefox", "kitty"), "Normal", 900)], ["discord"]))

    def test_restore_uses_the_layout_saved_for_the_enabled_monitors(self):
        self.env.write_state([EXPECTED_DP1, EXPECTED_EDP1], [SINGLE_DP1])
        self.niri.disabled.add("eDP-1")
        self.niri.spawn_opens = {"firefox": ws(1), "kitty": ws(1)}
        self.assertEqual(self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1"), 0)
        self.assertEqual(self.niri.layout(ov("DP-1")), SINGLE_DP1_OVERLAY)
        self.assertEqual(self.niri.layout(ov("eDP-1")), ([], []))
        self.assertEqual(self.niri.layout(ws(2)), ([(("firefox", "kitty"), "Normal", 900)], ["discord"]))

    def test_restore_without_state_file_does_nothing(self):
        self.env.state.unlink()
        self.assertEqual(self.env.run("restore", "--wait"), 0)
        self.assertEqual(self.niri.actions, [])


class WaitTest(unittest.TestCase):
    def setUp(self):
        self.niri = FakeNiri({"DP-1": DELL}, [("DP-1", 1, None)])
        self.env = Env(self.niri)
        self.env.write_state([{
            **DELL, "connector": "DP-1", "normal_workspaces": [],
            "overlay": {"columns": [
                {"display": "normal", "width": 880, "windows": [{"app_id": "org.quickshell", "title": "Hub"}]},
                {"display": "normal", "width": 700, "windows": [{"app_id": "draft"}]},
            ], "floating": []},
        }])

    def tearDown(self):
        self.env.close()

    def test_wait_arranges_after_late_windows_arrive(self):
        def open_later():
            self.env.server.subscribed.wait(5)
            self.niri.open_window(ov("DP-1"), "draft")
            time.sleep(0.05)
            self.niri.open_window(ov("DP-1"), "org.quickshell", "Hub")

        threading.Thread(target=open_later, daemon=True).start()
        self.assertEqual(self.env.run("restore", "--wait", "--wait-timeout", "5", "--settle", "0.1"), 0)
        self.assertEqual(self.niri.layout(ov("DP-1"))[0], [(("org.quickshell",), "Normal", 880), (("draft",), "Normal", 700)])

    def test_wait_times_out_and_arranges_what_arrived(self):
        self.niri.add_column(ov("DP-1"), [("draft", None)], width=300)
        start = time.monotonic()
        self.assertEqual(self.env.run("restore", "--wait", "--wait-timeout", "0.3", "--settle", "0.1"), 0)
        self.assertLess(time.monotonic() - start, 3)
        self.assertEqual(self.niri.layout(ov("DP-1"))[0], [(("draft",), "Normal", 700)])


class RunTest(unittest.TestCase):
    def test_run_restores_then_saves_after_changes_settle_and_exits_with_niri(self):
        niri = two_monitor_niri()
        env = Env(niri)
        try:
            result = {}

            def target():
                with mock.patch.dict(os.environ, env.env()):
                    result["code"] = MOD.main([
                        "niri-session-restore", "--config", str(env.config), "run",
                        "--wait-timeout", "1", "--settle", "0", "--debounce", "0.2",
                    ])

            thread = threading.Thread(target=target, daemon=True)
            thread.start()
            self.assertTrue(env.server.subscribed.wait(5))
            niri.open_window(ws(3), "kitty", "new")
            niri.open_window(ws(3), "kitty", "newer")

            def edp_columns():
                try:
                    saved = env.saved()
                except (OSError, ValueError):
                    return None
                edp = next(o for o in saved["topologies"][0]["outputs"] if o["connector"] == "eDP-1")
                return len(edp["normal_workspaces"][0]["columns"])

            deadline = time.monotonic() + 5
            while edp_columns() != 3 and time.monotonic() < deadline:
                time.sleep(0.05)
            self.assertEqual(edp_columns(), 3)
            env.close()
            thread.join(5)
            self.assertFalse(thread.is_alive())
            self.assertEqual(result["code"], 0)
        finally:
            try:
                env.close()
            except OSError:
                pass


class TopologyChangeTest(unittest.TestCase):
    """ログイン中にモニター構成が変わったら、オーバーレイだけをその構成で保存した配置に戻す。"""

    def setUp(self):
        self.niri = two_monitor_niri()
        self.env = Env(self.niri)
        self.env.write_state([EXPECTED_DP1, EXPECTED_EDP1], [SINGLE_DP1])
        self.result = {}

        def target():
            with mock.patch.dict(os.environ, self.env.env()):
                self.result["code"] = MOD.main([
                    "niri-session-restore", "--config", str(self.env.config), "run",
                    "--wait-timeout", "1", "--settle", "0", "--debounce", "0.2", "--topology-settle", "0.2",
                ])

        self.thread = threading.Thread(target=target, daemon=True)
        self.thread.start()
        # 1本目は復元中の待ち合わせ、2本目が保存を続ける EventStream。
        self.assertTrue(wait_until(lambda: self.env.server.subscriptions >= 2))
        with self.niri.lock:
            self.firefox = self.niri.places[ws(1)]["columns"][0]["ids"][0]
            self.niri.focused = self.firefox
            self.niri.overlay_open = False
        self.normal = {k: self.niri.layout(k) for k in (ws(1), ws(2), ws(3))}

    def tearDown(self):
        self.env.close()
        self.thread.join(5)
        self.assertFalse(self.thread.is_alive())

    def layout(self, place):
        with self.niri.lock:
            return self.niri.layout(place)

    def saved_overlays(self):
        try:
            dual = self.env.topology("DP-1", "eDP-1")
            single = self.env.topology("DP-1")
        except (OSError, ValueError):
            return None
        if dual is None or single is None:
            return None
        return {e["connector"]: e["overlay"] for e in dual}, {e["connector"]: e["overlay"] for e in single}

    def assert_saved_layouts_intact(self):
        expected = ({"DP-1": EXPECTED_DP1["overlay"], "eDP-1": EXPECTED_EDP1["overlay"]}, {"DP-1": SINGLE_DP1["overlay"]})
        time.sleep(0.5)
        self.assertEqual(self.saved_overlays(), expected)

    def assert_work_untouched(self):
        self.assertEqual(self.niri.focused, self.firefox)
        self.assertFalse(self.niri.overlay_open)
        self.assertEqual({k: self.niri.layout(k) for k in (ws(1), ws(2), ws(3))}, self.normal)

    def test_overlay_follows_dual_single_dual(self):
        self.niri.disable_output("eDP-1")
        self.assertTrue(wait_until(lambda: self.layout(ov("DP-1")) == SINGLE_DP1_OVERLAY))
        self.assertEqual(self.niri.workspaces[2]["output"], "DP-1")
        self.assert_saved_layouts_intact()
        self.assertEqual(self.niri.focused, self.firefox)
        self.assertFalse(self.niri.overlay_open)

        self.niri.enable_output("eDP-1")
        self.assertTrue(wait_until(lambda: self.layout(ov("eDP-1")) == EDP1_OVERLAY))
        self.assertEqual(self.layout(ov("DP-1")), DUAL_DP1_OVERLAY)
        self.assert_saved_layouts_intact()
        self.assert_work_untouched()

    def test_brief_disconnect_still_restores_dual_overlay(self):
        self.niri.disable_output("eDP-1")
        self.niri.enable_output("eDP-1")
        self.assertEqual(self.layout(ov("eDP-1")), ([], []))
        self.assertTrue(wait_until(lambda: self.layout(ov("eDP-1")) == EDP1_OVERLAY))
        self.assertEqual(self.layout(ov("DP-1")), DUAL_DP1_OVERLAY)
        self.assert_saved_layouts_intact()
        self.assert_work_untouched()

    def test_unknown_monitor_set_is_recorded_as_is(self):
        self.env.write_state([EXPECTED_DP1, EXPECTED_EDP1])
        self.niri.disable_output("eDP-1")
        self.assertTrue(wait_until(lambda: self.env.state.exists() and self.env.topology("DP-1") is not None))
        merged = self.layout(ov("DP-1"))
        self.assertEqual(merged[0][-1], (("twindesk",), "Normal", 900))
        self.assertEqual(self.env.topology("DP-1")[0]["overlay"]["columns"][-1]["windows"], [{"app_id": "twindesk", "height": 1000}])


LATE_RECORD = {
    **DELL, "connector": "DP-1", "normal_workspaces": [],
    "overlay": {"columns": [
        {"display": "normal", "width": 880, "windows": [{"app_id": "org.quickshell", "title": "Hub", "height": 620}]},
        {"display": "tabbed", "width": 1200, "windows": [
            {"app_id": "thunderbird", "height": 1000},
            {"app_id": "discord", "height": 1000},
        ]},
        {"display": "normal", "width": 700, "windows": [{"app_id": "draft", "height": 1000}]},
        {"display": "normal", "width": 600, "windows": [{"app_id": "slack", "height": 1000}]},
    ], "floating": []},
}
LATE_FULL_OVERLAY = [
    (("org.quickshell",), "Normal", 880),
    (("thunderbird", "discord"), "Tabbed", 1200),
    (("draft",), "Normal", 700),
    (("slack",), "Normal", 600),
]


class LateOverlayTest(unittest.TestCase):
    """ログイン時の待ち合わせに間に合わなかったオーバーレイのウィンドウを、開いた時点で記録どおりに置く。"""

    def setUp(self):
        self.niri = FakeNiri({"DP-1": DELL}, [("DP-1", 1, None)])
        self.niri.add_column(ov("DP-1"), [("draft", None)], width=300)
        self.niri.add_column(ov("DP-1"), [("slack", None)], width=300)
        [self.kitty] = self.niri.add_column(ws(1), [("kitty", "work")], width=600)
        self.env = Env(self.niri)
        self.env.write_state([LATE_RECORD])
        self.thread = None

    def tearDown(self):
        self.env.close()
        if self.thread is not None:
            self.thread.join(5)
            self.assertFalse(self.thread.is_alive())

    def start(self, restored=((("draft",), "Normal", 700), (("slack",), "Normal", 600))):
        def target():
            with mock.patch.dict(os.environ, self.env.env()):
                MOD.main([
                    "niri-session-restore", "--config", str(self.env.config), "run",
                    "--wait-timeout", "3", "--settle", "0", "--debounce", "0.2",
                ])

        self.thread = threading.Thread(target=target, daemon=True)
        self.thread.start()
        # 1本目は復元中の待ち合わせ、2本目が保存を続ける EventStream。
        self.assertTrue(wait_until(lambda: self.env.server.subscriptions >= 2))
        self.assertTrue(wait_until(lambda: self.overlay() == list(restored)), self.overlay())
        with self.niri.lock:
            self.niri.focused = self.kitty
            self.niri.overlay_open = False

    def overlay(self):
        with self.niri.lock:
            return self.niri.layout(ov("DP-1"))[0]

    def saved_overlay(self):
        try:
            [entry] = self.env.saved()["topologies"][0]["outputs"]
        except (OSError, ValueError, KeyError, IndexError):
            return None
        return entry["overlay"]["columns"]

    def user_edit(self, edit):
        with self.niri.lock:
            edit(self.niri.places[ov("DP-1")]["columns"])
            self.niri.broadcast({"WindowLayoutsChanged": {"changes": []}})

    def assert_work_untouched(self):
        self.assertEqual(self.niri.focused, self.kitty)
        self.assertFalse(self.niri.overlay_open)

    def test_late_window_takes_its_saved_place_without_waiting_for_missing_apps(self):
        self.start()
        hub = self.niri.open_window(ov("DP-1"), "org.quickshell", "Hub")
        expected = [(("org.quickshell",), "Normal", 880), (("draft",), "Normal", 700), (("slack",), "Normal", 600)]
        self.assertTrue(wait_until(lambda: self.overlay() == expected), self.overlay())
        self.assertEqual(self.niri.heights[hub], 620)
        self.assert_work_untouched()

    def test_late_windows_rejoin_their_saved_column_in_saved_order(self):
        self.start()
        self.niri.open_window(ov("DP-1"), "discord")
        self.assertTrue(wait_until(lambda: self.overlay()[0] == (("discord",), "Tabbed", 1200)), self.overlay())
        self.niri.open_window(ov("DP-1"), "thunderbird")
        self.assertTrue(wait_until(lambda: self.overlay()[0] == (("thunderbird", "discord"), "Tabbed", 1200)), self.overlay())
        self.niri.open_window(ov("DP-1"), "org.quickshell", "Hub")
        self.assertTrue(wait_until(lambda: self.overlay() == LATE_FULL_OVERLAY), self.overlay())
        self.assert_work_untouched()

    def test_discord_splash_leaves_the_saved_place_to_the_main_window(self):
        # Discord 1.0.168 は、題名 "Discord Updater" の浮動ウィンドウを先に出し、本体を開いてから閉じる。
        self.start()
        splash = self.niri.open_floating(ov("DP-1"), "discord", "Discord Updater")
        self.niri.open_window(ov("DP-1"), "discord", "Discord")
        self.assertTrue(wait_until(lambda: self.overlay()[0] == (("discord",), "Tabbed", 1200)), self.overlay())
        with self.niri.lock:
            self.assertEqual(MOD.arrange([self.niri.window(splash)]), {"columns": [], "floating": []})
        self.niri.close_window(splash)
        expected = [(("discord",), "Tabbed", 1200), (("draft",), "Normal", 700), (("slack",), "Normal", 600)]
        self.assertTrue(wait_until(lambda: self.overlay() == expected), self.overlay())
        self.assert_work_untouched()

    def test_autosave_keeps_unopened_windows_and_records_user_changes(self):
        self.start()
        self.user_edit(lambda cols: cols[0].update(width=500))
        record = LATE_RECORD["overlay"]["columns"]
        expected = [record[0], record[1], dict(record[2], width=500), record[3]]
        self.assertTrue(wait_until(lambda: self.saved_overlay() == expected), self.saved_overlay())

    def test_closed_restored_window_is_not_kept_by_autosave(self):
        self.start()
        slack = self.niri.places[ov("DP-1")]["columns"][1]["ids"][0]
        self.niri.close_window(slack)
        record = LATE_RECORD["overlay"]["columns"]
        self.assertTrue(wait_until(lambda: self.saved_overlay() == record[:3]), self.saved_overlay())

    def test_late_window_leaves_user_reordering_and_widths_alone(self):
        self.start()

        def swap(cols):
            cols[0]["width"] = 500
            cols.reverse()

        self.user_edit(swap)
        self.niri.open_window(ov("DP-1"), "org.quickshell", "Hub")
        expected = [(("slack",), "Normal", 600), (("org.quickshell",), "Normal", 880), (("draft",), "Normal", 500)]
        self.assertTrue(wait_until(lambda: self.overlay() == expected), self.overlay())
        self.assert_work_untouched()

    def test_window_opened_between_restore_and_saver_is_placed(self):
        original = MOD.enabled_names

        def open_hub_first(path):
            self.niri.open_window(ov("DP-1"), "org.quickshell", "Hub")
            return original(path)

        expected = [(("org.quickshell",), "Normal", 880), (("draft",), "Normal", 700), (("slack",), "Normal", 600)]
        with mock.patch.object(MOD, "enabled_names", side_effect=open_hub_first):
            self.start(restored=expected)


class LoginOverlayNotGatedTest(unittest.TestCase):
    """通常のワークスペースのアプリを待っている間も、オーバーレイは開いている分から並べる。"""

    def setUp(self):
        self.niri = FakeNiri({"DP-1": DELL}, [("DP-1", 1, None)])
        self.niri.add_column(ov("DP-1"), [("slack", None)], width=300)
        self.niri.add_column(ov("DP-1"), [("draft", None)], width=300)
        self.env = Env(self.niri)
        firefox = {"idx": 1, "name": None, "columns": [
            {"display": "normal", "width": 1100, "windows": [{"app_id": "firefox", "launch_command": ["firefox"], "height": 1000}]},
        ], "floating": []}
        self.env.write_state([dict(LATE_RECORD, normal_workspaces=[firefox])])
        # firefox は起動しても開かないので、通常のワークスペースの待ち合わせは --wait-timeout まで続く。

        def target():
            with mock.patch.dict(os.environ, self.env.env()):
                MOD.main([
                    "niri-session-restore", "--config", str(self.env.config), "run",
                    "--wait-timeout", "4", "--settle", "0", "--debounce", "0.2",
                ])

        self.thread = threading.Thread(target=target, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.env.close()
        self.thread.join(10)
        self.assertFalse(self.thread.is_alive())

    def overlay(self):
        with self.niri.lock:
            return self.niri.layout(ov("DP-1"))[0]

    def test_overlay_is_arranged_and_late_windows_placed_during_the_normal_wait(self):
        self.assertTrue(wait_until(lambda: self.overlay() == [(("draft",), "Normal", 700), (("slack",), "Normal", 600)], timeout=2), self.overlay())
        self.niri.open_window(ov("DP-1"), "org.quickshell", "Hub")
        expected = [(("org.quickshell",), "Normal", 880), (("draft",), "Normal", 700), (("slack",), "Normal", 600)]
        self.assertTrue(wait_until(lambda: self.overlay() == expected, timeout=2), self.overlay())
        # まだ通常のワークスペースを待っている（保存用の EventStream をつないでいない）。
        self.assertEqual(self.env.server.subscriptions, 1)


class LateOverlayBounceTest(unittest.TestCase):
    """まだ開いていないオーバーレイの記録は、モニターが瞬断して同じ組に戻っても自動保存で消えない。"""

    def test_brief_disconnect_keeps_unopened_record_and_still_places_it(self):
        niri = two_monitor_niri()
        hub = niri.places[ov("DP-1")]["columns"][0]["ids"][0]
        niri.take(hub)
        del niri.apps[hub]
        env = Env(niri)
        env.write_state([EXPECTED_DP1, EXPECTED_EDP1], [SINGLE_DP1])
        result = {}

        def target():
            with mock.patch.dict(os.environ, env.env()):
                result["code"] = MOD.main([
                    "niri-session-restore", "--config", str(env.config), "run",
                    "--wait-timeout", "1", "--settle", "0", "--debounce", "0.2", "--topology-settle", "0.2",
                ])

        thread = threading.Thread(target=target, daemon=True)
        thread.start()
        try:
            self.assertTrue(wait_until(lambda: env.server.subscriptions >= 2))
            niri.disable_output("eDP-1")
            niri.enable_output("eDP-1")
            self.assertTrue(wait_until(lambda: niri.layout(ov("eDP-1")) == EDP1_OVERLAY))
            # 並べ直したあとの保存を待つ。
            time.sleep(0.8)
            dual = {e["connector"]: e["overlay"] for e in env.topology("DP-1", "eDP-1")}
            self.assertEqual(dual["DP-1"], EXPECTED_DP1["overlay"])
            niri.open_window(ov("DP-1"), "org.quickshell", "Hub")
            self.assertTrue(wait_until(lambda: niri.layout(ov("DP-1")) == DUAL_DP1_OVERLAY), niri.layout(ov("DP-1")))
        finally:
            env.close()
            thread.join(5)


class AlignOverlayTest(unittest.TestCase):
    def test_matching_overlay_sends_no_actions(self):
        niri = two_monitor_niri()
        env = Env(niri)
        try:
            client = MOD.Niri(env.server.path)
            try:
                state = {"version": 2, "topologies": [{"outputs": [EXPECTED_DP1, EXPECTED_EDP1]}]}
                self.assertEqual(MOD.align_overlay(client, state).slots, [])
            finally:
                client.close()
            self.assertEqual(niri.actions, [])
        finally:
            env.close()


if __name__ == "__main__":
    unittest.main()
