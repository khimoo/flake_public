import argparse
import json
import os
import pathlib
import select
import shlex
import signal
import socket
import sys
import tempfile
import time

HUB_APP_ID = "org.quickshell"
HUB_TITLE = "Hub"
# 起動中だけ出て、本体のウィンドウが開くと閉じるウィンドウ（(app_id, title)）。保存せず、記録の位置も渡さない。
# Wayland にはスプラッシュかどうかを伝える仕組みが無いので、アプリごとに題名で見分ける。
# Discord 1.0.168 のスプラッシュは、最初の WindowOpenedOrChanged から題名が "Discord Updater" になっている。
TRANSIENT_WINDOWS = frozenset({("discord", "Discord Updater")})
STATE_VERSION = 2
FIELD_CODES = ("%f", "%F", "%u", "%U", "%i", "%c", "%k", "%d", "%D", "%n", "%N", "%v", "%m")
SAVE_EVENTS = frozenset({
    "WorkspacesChanged",
    "WindowsChanged",
    "WindowOpenedOrChanged",
    "WindowClosed",
    "WindowLayoutsChanged",
})


class NiriError(Exception):
    pass


def log(message):
    print(f"niri-session-restore: {message}", file=sys.stderr, flush=True)


def socket_path():
    path = os.environ.get("NIRI_SOCKET")
    if not path:
        raise NiriError("NIRI_SOCKET が設定されていません（Niri のセッションで実行してください）")
    return path


def connect(path):
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        sock.connect(path)
    except OSError:
        sock.close()
        raise
    return sock


class Niri:
    """niri-ipc の socket.rs と同じく、1行1 JSON の要求と応答を1本の接続でやり取りする。"""

    def __init__(self, path):
        self.sock = connect(path)
        self.reader = self.sock.makefile("r", encoding="utf-8")

    def close(self):
        self.reader.close()
        self.sock.close()

    def request(self, req):
        self.sock.sendall((json.dumps(req) + "\n").encode("utf-8"))
        line = self.reader.readline()
        if not line:
            raise NiriError("Niri が接続を閉じました")
        reply = json.loads(line)
        if "Err" in reply:
            raise NiriError(str(reply["Err"]))
        return reply["Ok"]

    def action(self, name, **fields):
        self.request({"Action": {name: fields}})

    def outputs(self):
        return self.request("Outputs")["Outputs"]

    def workspaces(self):
        return self.request("Workspaces")["Workspaces"]

    def windows(self):
        return self.request("Windows")["Windows"]

    def overlay_open(self):
        return bool(self.request("OverlayState")["OverlayState"]["open"])


def default_state_path():
    state_home = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    return pathlib.Path(state_home) / "niri-session" / "session.json"


def load_config(path):
    if not path:
        return {"skip_spawn_apps": []}
    data = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
    return {"skip_spawn_apps": list(data.get("skip_spawn_apps", []))}


def load_state(path):
    empty = {"version": STATE_VERSION, "topologies": []}
    try:
        data = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return empty
    if not isinstance(data, dict):
        return empty
    if data.get("version") == 1 and isinstance(data.get("outputs"), list):
        # version 1 は無効にしたモニターも空のまま記録していた。ウィンドウのあるモニターだけを1つの構成とみなす。
        used = [e for e in data["outputs"] if isinstance(e, dict) and window_count(e) > 0]
        return {"version": STATE_VERSION, "topologies": [{"outputs": used}] if used else []}
    if data.get("version") != STATE_VERSION or not isinstance(data.get("topologies"), list):
        return empty
    return data


def atomic_write_json(path, data):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, tmp_name = tempfile.mkstemp(prefix=".session.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
        os.chmod(tmp_name, 0o600)
        os.replace(tmp_name, path)
    except BaseException:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


# --- .desktop から起動コマンドを探す ------------------------------------------


def application_dirs():
    data_home = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    data_dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    return [pathlib.Path(d) / "applications" for d in [data_home, *data_dirs.split(":")] if d]


def parse_desktop_entry(path):
    entry = {}
    in_group = False
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return None
    for line in lines:
        line = line.strip()
        if line.startswith("["):
            in_group = line == "[Desktop Entry]"
            continue
        if in_group and "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            entry.setdefault(key.strip(), value.strip())
    return entry


def exec_argv(entry):
    raw = entry.get("Exec")
    if not raw:
        return None
    try:
        tokens = shlex.split(raw)
    except ValueError:
        return None
    argv = []
    for token in tokens:
        if token in FIELD_CODES:
            continue
        for code in FIELD_CODES:
            token = token.replace(code, "")
        token = token.replace("%%", "%")
        if token:
            argv.append(token)
    if not argv:
        return None
    if entry.get("Terminal", "").lower() == "true":
        argv = ["xdg-terminal-exec", *argv]
    return argv


class DesktopIndex:
    """XDG の優先順で .desktop を読み、同じ ID は先に見つけたもの（ユーザー側）だけを使う。"""

    def __init__(self, dirs=None):
        self.entries = []
        seen = set()
        for base in dirs if dirs is not None else application_dirs():
            if not base.is_dir():
                continue
            for path in sorted(base.rglob("*.desktop")):
                desktop_id = str(path.relative_to(base))[: -len(".desktop")].replace("/", "-")
                if desktop_id in seen:
                    continue
                seen.add(desktop_id)
                entry = parse_desktop_entry(path)
                if entry is None or entry.get("Type", "Application") != "Application":
                    continue
                if entry.get("Hidden", "").lower() == "true":
                    continue
                self.entries.append((desktop_id, entry))

    def command(self, app_id):
        lowered = app_id.lower()
        tiers = (
            lambda i, e: i == app_id,
            lambda i, e: i.lower() == lowered,
            lambda i, e: e.get("StartupWMClass", "").lower() == lowered,
        )
        candidates = []
        for matches in tiers:
            candidates += [e for i, e in self.entries if matches(i, e) and e not in candidates]
        visible = [e for e in candidates if e.get("NoDisplay", "").lower() != "true"]
        for entry in visible or candidates:
            argv = exec_argv(entry)
            if argv:
                return argv
        return None


class Launcher:
    """保存のたびに .desktop を読み直さないよう、見つかった起動コマンドだけを覚える。"""

    def __init__(self, skip, dirs=None):
        self.skip = set(skip)
        self.dirs = dirs
        self.found = {}

    def __call__(self, app_id):
        if app_id in self.skip:
            return None
        if app_id not in self.found:
            argv = DesktopIndex(self.dirs).command(app_id)
            if argv is None:
                return None
            self.found[app_id] = argv
        return self.found[app_id]


# --- 保存 -------------------------------------------------------------------


def output_key(make, model, serial, connector):
    """モニターの同一性。make と model が両方空のとき（仮想出力など）だけコネクタ名で見分ける。"""
    if not make and not model:
        return ("connector", connector or "")
    return ("monitor", make or "", model or "", serial or "")


def entry_key(entry):
    return output_key(entry.get("make"), entry.get("model"), entry.get("serial"), entry.get("connector"))


def enabled_outputs(outputs):
    """kanshi などで無効にしたモニターも Outputs に残り、current_mode が null になる。"""
    return {name: o for name, o in outputs.items() if o.get("current_mode") is not None}


def topology_id(entries):
    return tuple(sorted(entry_key(e) for e in entries))


def live_topology(outputs):
    return tuple(sorted(output_key(o.get("make"), o.get("model"), o.get("serial"), n) for n, o in enabled_outputs(outputs).items()))


def saved_topology(state, outputs):
    """有効なモニターの組とちょうど同じ組で保存した記録。無ければ None。"""
    want = live_topology(outputs)
    return next((t["outputs"] for t in state["topologies"] if topology_id(t["outputs"]) == want), None)


def is_tiled(window):
    return window["layout"].get("pos_in_scrolling_layout") is not None


def is_transient(window):
    return (window.get("app_id"), window.get("title")) in TRANSIENT_WINDOWS


def window_ident(window):
    ident = {"app_id": window["app_id"]}
    if window["app_id"] == HUB_APP_ID and window.get("title"):
        ident["title"] = window["title"]
    return ident


def arrange(windows, launch=None):
    def ident(w):
        entry = window_ident(w)
        command = launch(w["app_id"]) if launch else None
        if command:
            entry["launch_command"] = command
        return entry

    windows = [w for w in windows if not is_transient(w)]
    by_column = {}
    for w in windows:
        if is_tiled(w):
            by_column.setdefault(w["layout"]["pos_in_scrolling_layout"][0], []).append(w)
    columns = []
    for col in sorted(by_column):
        tiles = sorted(by_column[col], key=lambda w: w["layout"]["pos_in_scrolling_layout"][1])
        display = "tabbed" if tiles[0]["layout"].get("column_display") == "Tabbed" else "normal"
        entries = []
        for w in tiles:
            entry = ident(w)
            entry["height"] = int(w["layout"]["window_size"][1])
            entries.append(entry)
        columns.append({"display": display, "width": int(tiles[0]["layout"]["window_size"][0]), "windows": entries})
    floating = []
    for w in windows:
        if not is_tiled(w):
            entry = ident(w)
            entry["width"] = int(w["layout"]["window_size"][0])
            entry["height"] = int(w["layout"]["window_size"][1])
            pos = w["layout"].get("tile_pos_in_workspace_view")
            if pos is not None:
                entry["x"] = float(pos[0])
                entry["y"] = float(pos[1])
            floating.append(entry)
    floating.sort(key=lambda e: (e["app_id"], e.get("title", "")))
    return {"columns": columns, "floating": floating}


def snapshot(outputs, workspaces, windows, launch):
    windows = [w for w in windows if w.get("app_id")]
    entries = []
    for name in sorted(outputs):
        out = outputs[name]
        normal = []
        for ws in sorted((ws for ws in workspaces if ws.get("output") == name), key=lambda ws: ws["idx"]):
            mine = [w for w in windows if not w.get("is_in_overlay") and w.get("workspace_id") == ws["id"]]
            if mine:
                normal.append({"idx": ws["idx"], "name": ws.get("name"), **arrange(mine, launch)})
        overlay = [w for w in windows if w.get("is_in_overlay") and w.get("overlay_output") == name]
        entries.append({
            "make": out.get("make") or "",
            "model": out.get("model") or "",
            "serial": out.get("serial"),
            "connector": name,
            "normal_workspaces": normal,
            "overlay": arrange(overlay),
        })
    return entries


def window_count(entry):
    places = [*entry.get("normal_workspaces", []), entry.get("overlay", {})]
    return sum(
        sum(len(c.get("windows", [])) for c in p.get("columns", [])) + len(p.get("floating", []))
        for p in places
    )


def merge_state(existing, snapshots):
    """いまのモニター構成の記録だけを差し替え、別の構成で保存した記録は残す。"""
    merged = {topology_id(t["outputs"]): t for t in existing["topologies"]}
    merged[topology_id(snapshots)] = {"outputs": sorted(snapshots, key=entry_key)}
    return {"version": STATE_VERSION, "topologies": [merged[k] for k in sorted(merged)]}


def keep_late(snaps, late, windows):
    """まだ開いていないオーバーレイのウィンドウを、保存する配置の中の記録どおりの位置に書き足す。"""
    claims = dict(late.claims)
    for pi, place in enumerate(late.places):
        overlay = next((e["overlay"] for e in snaps if e["connector"] == place["output"]), None)
        if overlay is None:
            continue
        columns = live_columns([w for w in windows if w.get("is_in_overlay") and w.get("overlay_output") == place["output"]])
        for slot in late.slots:
            if slot["place"] != pi:
                continue
            if slot["col"] is None:
                overlay["floating"].append(slot["win"])
                continue
            marker = ("late", id(slot))
            claims[marker] = slot
            ci, ri = late_position(slot, columns, claims)
            if ri is None:
                saved = place["columns"][slot["col"]]
                columns.insert(ci, [marker])
                overlay["columns"].insert(ci, {"display": saved["display"], "width": saved["width"], "windows": [slot["win"]]})
            else:
                columns[ci].insert(ri, marker)
                overlay["columns"][ci]["windows"].insert(ri, slot["win"])
        overlay["floating"].sort(key=lambda e: (e["app_id"], e.get("title", "")))


def save_state(niri, path, launch, late=None):
    outputs = enabled_outputs(niri.outputs())
    if not outputs:
        return False
    windows = niri.windows()
    snaps = snapshot(outputs, niri.workspaces(), windows, launch)
    # ログアウト時の Niri はデーモンより先にウィンドウを閉じる。そのときの空の状態で前回の配置を消さない。
    if sum(window_count(s) for s in snaps) == 0:
        return False
    if late is not None and topology_id(snaps) == late.topology:
        keep_late(snaps, late, windows)
    existing = load_state(path)
    merged = merge_state(existing, snaps)
    if merged == existing:
        return False
    atomic_write_json(path, merged)
    return True


# --- 復元 -------------------------------------------------------------------


def topology_places(state, outputs):
    outputs = enabled_outputs(outputs)
    entries = saved_topology(state, outputs) if outputs else None
    if entries is None:
        return []
    live = {output_key(o.get("make"), o.get("model"), o.get("serial"), name): name for name, o in outputs.items()}
    places = []
    for entry in entries:
        name = live[entry_key(entry)]
        for ws in entry.get("normal_workspaces", []):
            places.append({"output": name, "workspace": {"idx": ws["idx"], "name": ws.get("name")}, **ws})
        overlay = entry.get("overlay", {})
        places.append({
            "output": name,
            "workspace": None,
            "columns": overlay.get("columns", []),
            "floating": overlay.get("floating", []),
        })
    return places


def slots_of(places):
    """保存した各ウィンドウの置き場所。col は 0 始まりの保存上の列番号で、浮動ウィンドウは None。"""
    slots = []
    for pi, place in enumerate(places):
        for col, column in enumerate(place.get("columns", [])):
            for row, win in enumerate(column.get("windows", [])):
                slots.append({"place": pi, "col": col, "row": row, "win": win})
        for win in place.get("floating", []):
            slots.append({"place": pi, "col": None, "row": None, "win": win})
    return slots


def same_workspace(want, ws):
    if ws is None:
        return False
    if want.get("name"):
        return ws.get("name") == want["name"]
    return ws.get("idx") == want["idx"]


def live_place(window, ws_by_id):
    """ウィンドウがいまある (モニター, ワークスペース)。オーバーレイのウィンドウはワークスペースが None。"""
    if window.get("is_in_overlay"):
        return window.get("overlay_output"), None
    ws = ws_by_id.get(window.get("workspace_id"))
    return (ws.get("output") if ws else None), ws


def matches(want, window):
    if is_transient(window):
        return False
    return window.get("app_id") == want.get("app_id") and ("title" not in want or window.get("title") == want["title"])


def assign(places, slots, windows, workspaces=()):
    """各置き場所に開いているウィンドウを1つずつ割り当てる。同じワークスペース、同じモニターの順に優先する。"""
    ws_by_id = {ws["id"]: ws for ws in workspaces}
    used = set()
    result = [None] * len(slots)
    for level in range(3):
        for i, slot in enumerate(slots):
            if result[i] is not None:
                continue
            place = places[slot["place"]]
            want = slot["win"]
            for w in windows:
                if w["id"] in used or not matches(want, w):
                    continue
                if bool(w.get("is_in_overlay")) != (place["workspace"] is None):
                    continue
                output, ws = live_place(w, ws_by_id)
                if level < 2 and output != place["output"]:
                    continue
                if level == 0 and place["workspace"] is not None and not same_workspace(place["workspace"], ws):
                    continue
                result[i] = w["id"]
                used.add(w["id"])
                break
    return result


def spawn_missing(niri, places, slots, windows, skip):
    wanted = {}
    commands = {}
    for slot in slots:
        win = slot["win"]
        if places[slot["place"]]["workspace"] is None or win["app_id"] in skip or not win.get("launch_command"):
            continue
        wanted.setdefault(win["app_id"], []).append(slot)
        commands.setdefault(win["app_id"], win["launch_command"])
    spawned = []
    for app_id, app_slots in wanted.items():
        open_count = sum(1 for w in windows if not w.get("is_in_overlay") and w.get("app_id") == app_id)
        missing = len(app_slots) - open_count
        for _ in range(max(missing, 0)):
            niri.action("Spawn", command=list(commands[app_id]))
        if missing > 0:
            spawned += app_slots
    return spawned


def expected_slots(places, slots, windows, spawned):
    """待つ対象。オーバーレイの全ウィンドウ、起動したアプリ、起動時にすでに開いていたアプリ。"""
    present = {w.get("app_id") for w in windows if not w.get("is_in_overlay")}
    spawned_ids = {id(s) for s in spawned}
    return [
        s for s in slots
        if places[s["place"]]["workspace"] is None or id(s) in spawned_ids or s["win"]["app_id"] in present
    ]


def apply_event(windows, event):
    if "WindowsChanged" in event:
        windows.clear()
        for w in event["WindowsChanged"]["windows"]:
            windows[w["id"]] = w
    elif "WindowOpenedOrChanged" in event:
        w = event["WindowOpenedOrChanged"]["window"]
        windows[w["id"]] = w
    elif "WindowClosed" in event:
        windows.pop(event["WindowClosed"]["id"], None)
    elif "WindowLayoutsChanged" in event:
        for wid, layout in event["WindowLayoutsChanged"]["changes"]:
            if wid in windows:
                windows[wid]["layout"] = layout


class EventStream:
    def __init__(self, path):
        self.sock = connect(path)
        self.sock.sendall(b'"EventStream"\n')
        self.buf = b""
        self.handled = False

    def close(self):
        self.sock.close()

    def read(self, timeout):
        """timeout 秒まで待って届いたイベントを返す。接続が切れたら None。"""
        readable, _, _ = select.select([self.sock], [], [], max(timeout, 0))
        if not readable:
            return []
        chunk = self.sock.recv(65536)
        if not chunk:
            return None
        self.buf += chunk
        events = []
        while b"\n" in self.buf:
            line, self.buf = self.buf.split(b"\n", 1)
            msg = json.loads(line)
            if not self.handled:
                if "Err" in msg:
                    raise NiriError(str(msg["Err"]))
                self.handled = True
                continue
            events.append(msg)
        return events


def wait_for_windows(path, places, slots, timeout, settle, late=None):
    """slots がそろうまで待つ。待っている間も、late の記録に合うオーバーレイのウィンドウは開いた時点で置く。"""
    stream = EventStream(path)
    try:
        windows = {}
        seen_normal = set()
        deadline = time.monotonic() + timeout
        settle_deadline = None
        ready = False
        while True:
            end = deadline if settle_deadline is None else min(deadline, settle_deadline)
            remaining = end - time.monotonic()
            if remaining <= 0:
                return ready, late
            events = stream.read(remaining)
            if events is None:
                return ready, late
            for event in events:
                apply_event(windows, event)
                seen_normal.update(wid for wid, w in windows.items() if not w.get("is_in_overlay"))
            if late is not None and stream.handled:
                late = place_arrivals(path, late, windows, seen_normal)
            if not ready and stream.handled and all(
                wid is not None for wid in assign(places, slots, list(windows.values()))
            ):
                ready = True
                settle_deadline = time.monotonic() + settle
    finally:
        stream.close()


def find_window(windows, wid):
    return next((w for w in windows if w["id"] == wid), None)


def place_members(place, windows, workspaces):
    if place["workspace"] is None:
        return [w for w in windows if w.get("is_in_overlay") and w.get("overlay_output") == place["output"]]
    ws = next(
        (ws for ws in workspaces if ws.get("output") == place["output"] and same_workspace(place["workspace"], ws)),
        None,
    )
    if ws is None:
        return []
    return [w for w in windows if not w.get("is_in_overlay") and w.get("workspace_id") == ws["id"]]


def live_columns(members):
    by_col = {}
    for w in members:
        if is_tiled(w):
            col, row = w["layout"]["pos_in_scrolling_layout"]
            by_col.setdefault(col, []).append((row, w["id"]))
    return [[wid for _, wid in sorted(tiles)] for _, tiles in sorted(by_col.items())]


def target_columns(slots, assigned):
    columns = {}
    for slot, wid in zip(slots, assigned):
        if wid is None or slot["col"] is None:
            continue
        columns.setdefault(slot["place"], {}).setdefault(slot["col"], []).append((slot["row"], wid, slot))
    return {pi: [sorted(cols[c], key=lambda t: t[0]) for c in sorted(cols)] for pi, cols in columns.items()}


def move_to_places(niri, places, slots, assigned):
    windows = niri.windows()
    ws_by_id = {ws["id"]: ws for ws in niri.workspaces()}
    order = sorted(
        (i for i, wid in enumerate(assigned) if wid is not None),
        key=lambda i: (places[slots[i]["place"]]["output"], (places[slots[i]["place"]]["workspace"] or {}).get("idx", 0)),
    )
    for i in order:
        place = places[slots[i]["place"]]
        w = find_window(windows, assigned[i])
        output, ws = live_place(w, ws_by_id)
        if output != place["output"]:
            niri.action("MoveWindowToMonitor", id=w["id"], output=place["output"])
        target = place["workspace"]
        if target is not None and (output != place["output"] or not same_workspace(target, ws)):
            reference = {"Name": target["name"]} if target.get("name") else {"Index": target["idx"]}
            niri.action("MoveWindowToWorkspace", window_id=w["id"], reference=reference, focus=False)


def set_floating(niri, slots, assigned):
    windows = niri.windows()
    for slot, wid in zip(slots, assigned):
        if wid is None:
            continue
        w = find_window(windows, wid)
        if slot["col"] is None:
            if is_tiled(w):
                niri.action("MoveWindowToFloating", id=wid)
            niri.action("SetWindowWidth", id=wid, change={"SetFixed": int(slot["win"]["width"])})
            niri.action("SetWindowHeight", id=wid, change={"SetFixed": int(slot["win"]["height"])})
            if "x" in slot["win"] and "y" in slot["win"]:
                niri.action(
                    "MoveFloatingWindow",
                    id=wid,
                    x={"SetFixed": float(slot["win"]["x"])},
                    y={"SetFixed": float(slot["win"]["y"])},
                )
        elif not is_tiled(w):
            niri.action("MoveWindowToTiling", id=wid)


def expel_misgrouped(niri, places, targets):
    wanted = {tuple(wid for _, wid, _ in col) for cols in targets.values() for col in cols}
    windows = niri.windows()
    # expel で列が変わらなかったときに同じ列を出し続けないよう、ウィンドウ数を上限にする。
    for _ in range(len(windows) + 1):
        windows = niri.windows()
        workspaces = niri.workspaces()
        bad = next(
            (
                ids
                for pi in targets
                for ids in live_columns(place_members(places[pi], windows, workspaces))
                if len(ids) > 1 and tuple(ids) not in wanted
            ),
            None,
        )
        if bad is None:
            return
        niri.action("FocusWindow", id=bad[-1])
        niri.action("ExpelWindowFromColumn")
    raise NiriError("列からウィンドウを出せませんでした")


def build_columns(niri, places, targets):
    for pi, columns in targets.items():
        place = places[pi]
        for col_idx, tiles in enumerate(columns, start=1):
            saved = place["columns"][tiles[0][2]["col"]]
            ids = [wid for _, wid, _ in tiles]
            w0 = ids[0]
            niri.action("FocusWindow", id=w0)
            niri.action("MoveColumnToIndex", index=col_idx, focus=True)
            niri.action("SetColumnWidth", change={"SetFixed": int(saved["width"])})
            current = live_columns(place_members(place, niri.windows(), niri.workspaces()))
            if ids not in current:
                for wid in ids[1:]:
                    niri.action("FocusWindow", id=wid)
                    niri.action("MoveColumnToIndex", index=col_idx + 1, focus=True)
                    niri.action("FocusWindow", id=w0)
                    niri.action("ConsumeWindowIntoColumn")
            niri.action("FocusWindow", id=w0)
            display = "Tabbed" if saved.get("display") == "tabbed" else "Normal"
            niri.action("SetColumnDisplay", display=display)
            for _, wid, slot in tiles:
                height = slot["win"].get("height")
                if height:
                    niri.action("SetWindowHeight", id=wid, change={"SetFixed": int(height)})
            niri.action("FocusWindow", id=w0)
            niri.action("SetColumnWidth", change={"SetFixed": int(saved["width"])})


def reconcile(niri, places):
    slots = slots_of(places)
    assigned = assign(places, slots, niri.windows(), niri.workspaces())
    if all(wid is None for wid in assigned):
        return slots, assigned
    move_to_places(niri, places, slots, assigned)
    set_floating(niri, slots, assigned)
    targets = target_columns(slots, assigned)
    expel_misgrouped(niri, places, targets)
    build_columns(niri, places, targets)
    return slots, assigned


def normal_places(places):
    return [p for p in places if p["workspace"] is not None]


def restore(niri, sock_path, state, config, wait, wait_timeout, settle, login=False):
    """login のときは、オーバーレイを通常のワークスペースの待ち合わせより先に並べ、まだ開いていない記録を返す。

    オーバーレイの記録は待ち合わせの対象にせず、待っている間とその後に開いたウィンドウを1つずつ置く。
    """
    outputs = niri.outputs()
    places = topology_places(state, outputs)
    if not places:
        return None
    late = None
    if login:
        topology = live_topology(outputs)
        late = pending_only(align_overlay(niri, state))
        places = normal_places(places)
    slots = slots_of(places)
    windows = niri.windows()
    spawned = spawn_missing(niri, places, slots, windows, set(config["skip_spawn_apps"]))
    if wait or spawned:
        expected = expected_slots(places, slots, windows, spawned)
        ready, late = wait_for_windows(sock_path, places, expected, wait_timeout, settle, late)
        if not ready:
            log("待っている間にそろわなかったウィンドウがあります。そろった分だけ並べます")
        # 待っている間に kanshi が最初のプロファイルを当て、モニターを無効にしていることがある。
        outputs = niri.outputs()
        places = topology_places(state, outputs)
        if not places:
            return None
        if login:
            if live_topology(outputs) != topology:
                late = pending_only(align_overlay(niri, state))
            places = normal_places(places)
    was_open = niri.overlay_open()
    # Niri はオーバーレイが開いている間の MoveWindowToWorkspace を無視するので、先に閉じる。
    if was_open:
        niri.action("CloseOverlay")
    reconcile(niri, normal_places(places))
    if not login:
        reconcile(niri, [p for p in places if p["workspace"] is None])
    return_focus(niri, was_open)
    return late


def pending_only(late):
    return late if late is not None and late.slots else None


class LateOverlay:
    """オーバーレイを並べ直したときに開いていなかった記録（slots）と、記録の位置に置いたウィンドウ（claims）。

    保存はこの記録を残し、あとから開いたウィンドウはこの記録の位置へ1つずつ置く。どちらも、いまのモニターの組が
    topology と同じときだけ行う。
    """

    def __init__(self, topology, places, slots, assigned):
        self.topology = topology
        self.places = places
        self.slots = [s for s, wid in zip(slots, assigned) if wid is None]
        self.claims = {wid: s for s, wid in zip(slots, assigned) if wid is not None}

    def claim(self, windows, seen_normal):
        """記録に合うオーバーレイのウィンドウを記録に結び付け、(記録, ウィンドウ ID) の組で返す。"""
        found = []
        for w in sorted(windows.values(), key=lambda w: w["id"]):
            # 通常のワークスペースから移されたウィンドウは、ユーザーが置いた場所のままにする。
            if not w.get("is_in_overlay") or w["id"] in self.claims or w["id"] in seen_normal:
                continue
            slot = next((s for s in self.slots if matches(s["win"], w)), None)
            if slot is None:
                continue
            self.slots.remove(slot)
            self.claims[w["id"]] = slot
            found.append((slot, w["id"]))
        return found

    def carry(self, previous):
        """組が変わる前にもまだ開いていなかったウィンドウの記録だけを待つ。ログイン後に閉じたウィンドウは待たない。"""
        waiting = [(s["win"]["app_id"], s["win"].get("title")) for s in previous.slots]
        kept = []
        for s in self.slots:
            ident = (s["win"]["app_id"], s["win"].get("title"))
            if ident in waiting:
                waiting.remove(ident)
                kept.append(s)
        self.slots = kept
        return pending_only(self)


def place_arrivals(path, late, windows, seen_normal):
    """記録に合うウィンドウを置き、まだ待つ記録が残っていれば late を返す。"""
    found = late.claim(windows, seen_normal)
    if found:
        place_once(path, late, found)
    return pending_only(late)


def late_position(slot, columns, claims):
    """遅れて開いたウィンドウを入れる位置。(列, 列の中の行) で、新しい列にするときは行が None。

    いまの列の順や幅には触らず、記録で同じ列にあったウィンドウの列へ入れる。無ければ、記録で直前にあった列の右か、
    直後にあった列の左に新しい列を作る。
    """
    def saved(wid):
        s = claims.get(wid)
        return s if s is not None and s["place"] == slot["place"] and s["col"] is not None else None

    for ci, ids in enumerate(columns):
        rows = [j for j, wid in enumerate(ids) if saved(wid) and saved(wid)["col"] == slot["col"]]
        if rows:
            earlier = [j for j in rows if saved(ids[j])["row"] < slot["row"]]
            return ci, (max(earlier) + 1 if earlier else min(rows))
    before = [(saved(wid)["col"], ci) for ci, ids in enumerate(columns) for wid in ids if saved(wid) and saved(wid)["col"] < slot["col"]]
    if before:
        return max(before)[1] + 1, None
    after = [(saved(wid)["col"], ci) for ci, ids in enumerate(columns) for wid in ids if saved(wid) and saved(wid)["col"] > slot["col"]]
    if after:
        return min(after)[1], None
    return len(columns), None


def place_late(niri, late, slot, wid):
    place = late.places[slot["place"]]
    windows = niri.windows()
    w = find_window(windows, wid)
    if w is None:
        return
    focused = next((x for x in windows if x.get("is_focused")), None)
    was_open = niri.overlay_open()
    if w.get("overlay_output") != place["output"]:
        niri.action("MoveWindowToMonitor", id=wid, output=place["output"])
    set_floating(niri, [slot], [wid])
    if slot["col"] is not None:
        others = [x for x in niri.windows() if x.get("is_in_overlay") and x.get("overlay_output") == place["output"] and x["id"] != wid]
        columns = live_columns(others)
        ci, ri = late_position(slot, columns, late.claims)
        niri.action("FocusWindow", id=wid)
        if ri is None:
            saved = place["columns"][slot["col"]]
            niri.action("MoveColumnToIndex", index=ci + 1, focus=True)
            niri.action("SetColumnDisplay", display="Tabbed" if saved.get("display") == "tabbed" else "Normal")
            niri.action("SetColumnWidth", change={"SetFixed": int(saved["width"])})
        else:
            niri.action("MoveColumnToIndex", index=ci + 2, focus=True)
            niri.action("FocusWindow", id=columns[ci][0])
            niri.action("ConsumeWindowIntoColumn")
            niri.action("FocusWindow", id=wid)
            for _ in range(len(columns[ci]) - ri):
                niri.action("MoveWindowUp", focus=True)
        height = slot["win"].get("height")
        if height:
            niri.action("SetWindowHeight", id=wid, change={"SetFixed": int(height)})
    if was_open and focused is not None:
        niri.action("FocusWindow", id=focused["id"])
    else:
        return_focus(niri, was_open, focused["id"] if focused and not focused.get("is_in_overlay") else None)


def align_overlay(niri, state):
    """オーバーレイだけを、いまのモニター構成で保存した配置に並べ直し、開いていなかった記録を LateOverlay で返す。

    いまの組の記録が無ければ None。通常のワークスペースは、Niri がモニターを外すと別のモニターへ移し、
    つなぎ直すと元のモニターへ戻す。オーバーレイは外したモニターの分が残りのモニターへ1列ずつ移され、
    つなぎ直しても戻らない。
    """
    outputs = niri.outputs()
    places = [p for p in topology_places(state, outputs) if p["workspace"] is None]
    if not places:
        return None
    windows = niri.windows()
    live = {
        p["output"]: arrange([w for w in windows if w.get("is_in_overlay") and w.get("overlay_output") == p["output"]])
        for p in places
    }
    if all(live[p["output"]] == {"columns": p["columns"], "floating": p["floating"]} for p in places):
        return LateOverlay(live_topology(outputs), places, [], [])
    was_open = niri.overlay_open()
    focused = next((w["id"] for w in windows if w.get("is_focused") and not w.get("is_in_overlay")), None)
    slots, assigned = reconcile(niri, places)
    return_focus(niri, was_open, focused)
    return LateOverlay(live_topology(outputs), places, slots, assigned)


def return_focus(niri, was_open, normal_window=None):
    if not was_open:
        niri.action("CloseOverlay")
        if normal_window is not None and find_window(niri.windows(), normal_window) is not None:
            niri.action("FocusWindow", id=normal_window)
        return
    hub = next(
        (w for w in niri.windows() if w.get("is_in_overlay") and w.get("app_id") == HUB_APP_ID and w.get("title") == HUB_TITLE),
        None,
    )
    if hub is not None:
        niri.action("FocusWindow", id=hub["id"])
    else:
        niri.action("OpenOverlay")


def cmd_save(args, config):
    niri = Niri(socket_path())
    try:
        save_state(niri, args.state, Launcher(config["skip_spawn_apps"]))
    finally:
        niri.close()
    return 0


def restore_once(path, args, config, wait, login=False):
    state = load_state(args.state)
    if not state["topologies"]:
        return None
    niri = Niri(path)
    try:
        return restore(niri, path, state, config, wait, args.wait_timeout, args.settle, login)
    finally:
        niri.close()


def cmd_restore(args, config):
    restore_once(socket_path(), args, config, args.wait)
    return 0


def niri_alive(path):
    try:
        Niri(path).close()
        return True
    except OSError:
        return False


def save_once(path, state_path, launch, late=None):
    niri = Niri(path)
    try:
        save_state(niri, state_path, launch, late)
    finally:
        niri.close()


def place_once(path, late, found):
    """記録を作ったときと違うモニター構成なら置かない。そのウィンドウは開いたものとして待つのをやめる。"""
    niri = Niri(path)
    try:
        if live_topology(niri.outputs()) != late.topology:
            return
        for slot, wid in found:
            place_late(niri, late, slot, wid)
    finally:
        niri.close()


def align_once(path, state_path):
    """(並べ直したか, align_overlay の結果)。有効なモニターが無い（切り替えの途中）ときは何もしない。"""
    niri = Niri(path)
    try:
        if not enabled_outputs(niri.outputs()):
            return False, None
        return True, align_overlay(niri, load_state(state_path))
    finally:
        niri.close()


def enabled_names(path):
    try:
        niri = Niri(path)
    except OSError:
        return None
    try:
        return set(enabled_outputs(niri.outputs()))
    except (NiriError, OSError, ValueError):
        return None
    finally:
        niri.close()


def workspace_outputs(event):
    """Niri は有効なモニターごとに必ずワークスペースを持つので、その出力名の組でモニター構成の変化を知る。"""
    if "WorkspacesChanged" not in event:
        return None
    return {ws.get("output") for ws in event["WorkspacesChanged"]["workspaces"]} - {None}


def run_saver(path, state_path, launch, debounce, topology_settle, outputs_seen=None, late=None):
    seen_normal = set()
    while True:
        try:
            stream = EventStream(path)
        except OSError:
            return
        try:
            # (時刻, "save" か "topology")。構成が変わったら保存を取り消す。整列前に保存すると、
            # Niri が寄せ集めたオーバーレイでその構成の記録を上書きしてしまう。
            pending = None
            windows = {}
            while True:
                if pending is not None and pending[0] <= time.monotonic():
                    kind = pending[1]
                    pending = None
                    if kind == "save":
                        save_once(path, state_path, launch, late)
                        continue
                    aligned, fresh = align_once(path, state_path)
                    if aligned:
                        # 記録の無い組では待っている記録をそのまま持ち越し、記録のある組へ戻ったときに使う。
                        if late is not None and fresh is not None:
                            late = fresh.carry(late)
                        pending = (time.monotonic() + debounce, "save")
                    continue
                events = stream.read(3600 if pending is None else pending[0] - time.monotonic())
                if events is None:
                    break
                for event in events:
                    apply_event(windows, event)
                    seen_normal.update(wid for wid, w in windows.items() if not w.get("is_in_overlay"))
                    names = workspace_outputs(event)
                    if names is None:
                        continue
                    if outputs_seen is not None and names != outputs_seen:
                        pending = (time.monotonic() + topology_settle, "topology")
                    outputs_seen = names
                if late is not None and (pending is None or pending[1] == "save"):
                    late = place_arrivals(path, late, windows, seen_normal)
                if (pending is None or pending[1] == "save") and any(next(iter(e), None) in SAVE_EVENTS for e in events):
                    pending = (time.monotonic() + debounce, "save")
        except (NiriError, OSError, ValueError) as exc:
            log(f"イベントの読み取りを続けられません: {exc}")
        finally:
            stream.close()
        if not niri_alive(path):
            return
        time.sleep(1)


def cmd_run(args, config):
    path = socket_path()
    late = None
    try:
        late = restore_once(path, args, config, wait=True, login=True)
    except (NiriError, OSError) as exc:
        log(f"復元できませんでした: {exc}")
    launch = Launcher(config["skip_spawn_apps"])
    run_saver(path, args.state, launch, args.debounce, args.topology_settle, enabled_names(path), late)
    return 0


def main(argv):
    parser = argparse.ArgumentParser(prog="niri-session-restore")
    parser.add_argument("--state", type=pathlib.Path, default=None)
    parser.add_argument("--config")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("save", help="いまのウィンドウ配置を保存する")
    p_restore = sub.add_parser("restore", help="保存した配置にウィンドウを並べ直す")
    p_run = sub.add_parser("run", help="ログイン時に復元し、以後は変化を保存し続ける")
    for p in (p_restore, p_run):
        p.add_argument("--wait-timeout", type=float, default=25.0)
        p.add_argument("--settle", type=float, default=1.5)
    p_restore.add_argument("--wait", action="store_true", help="保存したウィンドウが開くまで待つ")
    p_run.add_argument("--debounce", type=float, default=2.0)
    p_run.add_argument("--topology-settle", type=float, default=0.5, help="モニター構成が変わってから並べ直すまで待つ秒数")
    for p in sub.choices.values():
        p.add_argument("--state", type=pathlib.Path, default=argparse.SUPPRESS)
        p.add_argument("--config", default=argparse.SUPPRESS)
    args = parser.parse_args(argv[1:])
    if args.state is None:
        args.state = default_state_path()
    try:
        config = load_config(args.config)
        return {"save": cmd_save, "restore": cmd_restore, "run": cmd_run}[args.command](args, config)
    except (NiriError, OSError, ValueError) as exc:
        log(str(exc))
        return 1


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    sys.exit(main(sys.argv))
