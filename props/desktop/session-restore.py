import argparse
import contextlib
import itertools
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
# 保存せず、記録の位置も渡さない一時的なウィンドウ（(app_id, title)。title が None なら題名を問わない）。
# Wayland にはスプラッシュかどうかを伝える仕組みが無いので、アプリごとに題名で見分ける。
# Discord 1.0.168 のスプラッシュは、最初の WindowOpenedOrChanged から題名が "Discord Updater" になっている。
# ng-pin-edit は編集する付箋のファイルを引数で受け取るので、起動し直せない。
# plamo-lens は選んだときの画面を訳したもので、同じ内容を開き直せない。
TRANSIENT_WINDOWS = frozenset({("discord", "Discord Updater"), ("ng-pin-edit", None), ("plamo-lens", None)})
# Niri の Spawn が渡すトークンを外す。アプリはこれで自分のウィンドウを前に出せるので、元の位置へ移した直後に使うと、
# 移した先のワークスペースやオーバーレイへ画面が切り替わる。
WITHOUT_ACTIVATION_TOKEN = ["env", "-u", "XDG_ACTIVATION_TOKEN", "-u", "DESKTOP_STARTUP_ID"]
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
    app_id = window.get("app_id")
    return (app_id, window.get("title")) in TRANSIENT_WINDOWS or (app_id, None) in TRANSIENT_WINDOWS


def window_ident(window):
    ident = {"id": window["id"], "app_id": window["app_id"]}
    if window["app_id"] == HUB_APP_ID and window.get("title"):
        ident["title"] = window["title"]
    return ident


def floating_order(entry):
    return entry["app_id"], entry.get("title", "")


def open_window(win, overlay):
    """開いているウィンドウの記録。どのモニターを使っていても変わらないことだけを持つ。"""
    return {**{k: win[k] for k in ("app_id", "title") if k in win}, "overlay": overlay}


def windows_in(place):
    return [*(w for c in place["columns"] for w in c["windows"]), *place["floating"]]


def arrange(windows):
    """1つの置き場所の並び。ウィンドウの id も持つので、保存や記録との比較の前に without_ids で外す。"""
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
            entry = window_ident(w)
            entry["height"] = int(w["layout"]["window_size"][1])
            entries.append(entry)
        columns.append({"display": display, "width": int(tiles[0]["layout"]["window_size"][0]), "windows": entries})
    floating = []
    for w in windows:
        if not is_tiled(w):
            entry = window_ident(w)
            entry["width"] = int(w["layout"]["window_size"][0])
            entry["height"] = int(w["layout"]["window_size"][1])
            pos = w["layout"].get("tile_pos_in_workspace_view")
            if pos is not None:
                entry["x"] = float(pos[0])
                entry["y"] = float(pos[1])
            floating.append(entry)
    floating.sort(key=floating_order)
    return {"columns": columns, "floating": floating}


def without_ids(value):
    if isinstance(value, dict):
        return {k: without_ids(v) for k, v in value.items() if k != "id"}
    if isinstance(value, list):
        return [without_ids(v) for v in value]
    return value


def workspaces_on(workspaces, output):
    return sorted((ws for ws in workspaces if ws.get("output") == output), key=lambda ws: ws["idx"])


def snapshot(outputs, workspaces, windows):
    windows = [w for w in windows if w.get("app_id")]
    entries = []
    for name in sorted(outputs):
        out = outputs[name]
        normal = []
        for ws in workspaces_on(workspaces, name):
            mine = [w for w in windows if not w.get("is_in_overlay") and w.get("workspace_id") == ws["id"]]
            if mine:
                normal.append({"idx": ws["idx"], "name": ws.get("name"), **arrange(mine)})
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


def merge_state(existing, open_windows, snapshots):
    """いまのモニター構成の位置だけを差し替え、別の構成で保存した位置は残す。"""
    merged = {topology_id(t["outputs"]): t for t in existing["topologies"]}
    merged[topology_id(snapshots)] = {"outputs": sorted(snapshots, key=entry_key)}
    return {
        "version": STATE_VERSION,
        "open_windows": sorted(open_windows, key=lambda w: (w["overlay"], w["app_id"], w.get("title", ""))),
        "topologies": [merged[k] for k in sorted(merged)],
    }


def save_state(niri, path, session=None):
    outputs = enabled_outputs(niri.outputs())
    if not outputs:
        return False
    workspaces = niri.workspaces()
    windows = niri.windows()
    # 開いたばかりのウィンドウは、位置に戻してから保存する。いま保存すると、開くのを待つ記録と二重になる。
    if session is not None and session.unplaced(windows):
        return False
    snaps = snapshot(outputs, workspaces, windows)
    # ログアウト時の Niri はデーモンより先にウィンドウを閉じる。そのときの空の状態で前回の配置を消さない。
    if sum(window_count(s) for s in snaps) == 0:
        return False
    open_windows = [
        open_window(window_ident(w), bool(w.get("is_in_overlay")))
        for w in windows
        if w.get("app_id") and not is_transient(w)
    ]
    if session is not None:
        open_windows += [open_window(slot["win"], slot["overlay"]) for slot in session.pending]
        if session.topology == topology_id(snaps):
            add_pending(snaps, workspaces, session)
    existing = load_state(path)
    merged = merge_state(existing, open_windows, without_ids(snaps))
    if merged == existing:
        return False
    atomic_write_json(path, merged)
    return True


def add_pending(snaps, workspaces, session):
    """まだ開いていないウィンドウのうち、位置の記録があるものを、開いたときに入る位置へ書き足す。"""
    claims = dict(session.claims)
    entries = {e["connector"]: e for e in snaps}
    rows = {
        name: [
            {"idx": ws["idx"], "name": ws.get("name"), "ids": [
                w["id"] for e in entry["normal_workspaces"] if e["idx"] == ws["idx"] for w in windows_in(e)
            ]}
            for ws in workspaces_on(workspaces, name)
        ]
        for name, entry in entries.items()
    }
    for n, slot in enumerate(session.pending):
        if slot["place"] is None:
            continue
        place = session.places[slot["place"]]
        entry = entries[place["output"]]
        wid = f"pending-{n}"
        if is_overlay_place(place):
            target = entry["overlay"]
        else:
            table = rows[place["output"]]
            normal = entry["normal_workspaces"]
            idx, is_new = workspace_position(session.places, slot["place"], table, claims)
            if is_new:
                for row in [*table, *normal]:
                    if row["idx"] >= idx:
                        row["idx"] += 1
                table.append({"idx": idx, "name": None, "ids": []})
                table.sort(key=lambda r: r["idx"])
            row = next(r for r in table if r["idx"] == idx)
            row["ids"].append(wid)
            target = next((e for e in normal if e["idx"] == idx), None)
            if target is None:
                target = {"idx": idx, "name": row["name"], "columns": [], "floating": []}
                normal.append(target)
                normal.sort(key=lambda e: e["idx"])
        claims[wid] = slot
        win = {"id": wid, **slot["win"]}
        if slot["col"] is None:
            target["floating"].append(win)
            target["floating"].sort(key=floating_order)
            continue
        ci, ri = column_position(slot, [[w["id"] for w in c["windows"]] for c in target["columns"]], claims)
        if ri is None:
            target["columns"].insert(ci, {**place["columns"][slot["col"]], "windows": [win]})
        else:
            target["columns"][ci]["windows"].insert(ri, win)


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


def is_overlay_place(place):
    return place["workspace"] is None


def slots_of(places):
    """保存した各ウィンドウの置き場所。col は 0 始まりの保存上の列番号で、浮動ウィンドウは None。"""
    slots = []
    for pi, place in enumerate(places):
        overlay = is_overlay_place(place)
        for col, column in enumerate(place.get("columns", [])):
            for row, win in enumerate(column.get("windows", [])):
                slots.append({"place": pi, "col": col, "row": row, "win": win, "overlay": overlay})
        for win in place.get("floating", []):
            slots.append({"place": pi, "col": None, "row": None, "win": win, "overlay": overlay})
    return slots


def slots_for(open_windows, slots):
    """open_windows の1つずつに、slots から同じ層の置き場所を選ぶ。

    いまのモニターの組に位置の記録が無いものは、層だけを持つ（place が None）。
    """
    left = list(open_windows)
    found = []
    for slot in slots:
        window = open_window(slot["win"], slot["overlay"])
        if window in left:
            left.remove(window)
            found.append(slot)
    return found + [{"place": None, "col": None, "row": None, "win": w, "overlay": w["overlay"]} for w in left]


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


def assign(places, slots, windows, workspaces, same_layer=False):
    """各置き場所に開いているウィンドウを1つずつ割り当てる。

    同じワークスペース、同じモニターの同じ層、同じ層、それ以外の順に優先する。same_layer なら別の層からは割り当てない。
    """
    ws_by_id = {ws["id"]: ws for ws in workspaces}

    def distance(slot, window):
        if bool(window.get("is_in_overlay")) != slot["overlay"]:
            return 3
        if slot["place"] is None:
            return 2
        place = places[slot["place"]]
        output, ws = live_place(window, ws_by_id)
        if output != place["output"]:
            return 2
        return 0 if is_overlay_place(place) or same_workspace(place["workspace"], ws) else 1

    used = set()
    result = [None] * len(slots)
    for level in range(3 if same_layer else 4):
        for i, slot in enumerate(slots):
            if result[i] is not None:
                continue
            for w in windows:
                if w["id"] not in used and matches(slot["win"], w) and distance(slot, w) <= level:
                    result[i] = w["id"]
                    used.add(w["id"])
                    break
    return result


def spawn_missing(niri, missing, skip):
    """開いていないアプリを起動し、これから開くはずのものを返す。

    skip のアプリは systemd などほかの仕組みが起動するので、起動せずに待つ。
    """
    index = DesktopIndex()
    waiting = []
    for slot in missing:
        app_id = slot["win"]["app_id"]
        if app_id not in skip:
            command = index.command(app_id)
            if command is None:
                continue
            niri.action("Spawn", command=[*WITHOUT_ACTIVATION_TOKEN, *command])
        waiting.append(slot)
    return waiting


class EventStream:
    """windows は、イベントを当てたいまのウィンドウ（id ごと）。最初の一覧が届くまでは None。"""

    def __init__(self, path):
        self.windows = None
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
            self.apply(msg)
        return events

    def apply(self, event):
        if "WindowsChanged" in event:
            self.windows = {w["id"]: w for w in event["WindowsChanged"]["windows"]}
        elif self.windows is None:
            return
        elif "WindowOpenedOrChanged" in event:
            w = event["WindowOpenedOrChanged"]["window"]
            self.windows[w["id"]] = w
        elif "WindowClosed" in event:
            self.windows.pop(event["WindowClosed"]["id"], None)


def find_window(windows, wid):
    return next((w for w in windows if w["id"] == wid), None)


def neighbors(window, windows):
    """window と同じワークスペースか、同じモニターのオーバーレイにあるウィンドウ（window も含む）。"""
    def where(w):
        return (True, w.get("overlay_output")) if w.get("is_in_overlay") else (False, w.get("workspace_id"))

    return [w for w in windows if where(w) == where(window)]


def live_columns(members):
    by_col = {}
    for w in members:
        if is_tiled(w):
            col, row = w["layout"]["pos_in_scrolling_layout"]
            by_col.setdefault(col, []).append((row, w["id"]))
    return [[wid for _, wid in sorted(tiles)] for _, tiles in sorted(by_col.items())]


def column_position(slot, columns, claims):
    """記録で隣にあったウィンドウを目印に、slot が入る (列, 列の中の行) を返す。新しい列にするときは行が None。

    まだ開いていないウィンドウがあっても順番が決まるので、どの順に開いても記録の並びになる。
    """
    known = [
        (claims[wid]["col"], claims[wid]["row"], ci, ri)
        for ci, ids in enumerate(columns)
        for ri, wid in enumerate(ids)
        if wid in claims and claims[wid]["place"] == slot["place"] and claims[wid]["col"] is not None
    ]
    same = [k for k in known if k[0] == slot["col"]]
    if same:
        above = [k for k in same if k[1] < slot["row"]]
        if above:
            return max(above)[2], max(above)[3] + 1
        return min(same)[2:]
    left = [k for k in known if k[0] < slot["col"]]
    if left:
        return max(left)[2] + 1, None
    return (min(known)[2] if known else 0), None


def workspace_position(places, pi, rows, claims):
    """記録のワークスペース places[pi] に当たる (idx, 新しく作るか) を返す。

    rows は1つのモニターのワークスペースで、idx は 1 からの連番。Niri は空のワークスペースを残さないので、前の番号の
    アプリが開いていないと番号がずれる。ウィンドウを戻し終えたワークスペースとの前後関係を番号より優先する。
    """
    place = places[pi]
    saved = place["workspace"]
    if saved.get("name"):
        named = next((r for r in rows if r["name"] == saved["name"]), None)
        if named is not None:
            return named["idx"], False
    known = [
        (claims[wid]["place"], places[claims[wid]["place"]]["workspace"]["idx"], r["idx"])
        for r in rows
        for wid in r["ids"]
        if wid in claims
        and places[claims[wid]["place"]]["output"] == place["output"]
        and not is_overlay_place(places[claims[wid]["place"]])
    ]
    same = [idx for other, _, idx in known if other == pi]
    if same:
        return same[0], False
    first = max((idx for _, want, idx in known if want < saved["idx"]), default=0) + 1
    last = min((idx for _, want, idx in known if want > saved["idx"]), default=len(rows) + 1) - 1
    if first > last:
        return first, True
    return min(max(saved["idx"], first), last), False


def send_to_workspace(niri, places, claims, pi, window):
    place = places[pi]

    def live(without=None):
        workspaces = niri.workspaces()
        name = place["workspace"].get("name")
        output = next((ws["output"] for ws in workspaces if name and ws.get("name") == name), place["output"])
        members = [w for w in niri.windows() if not w.get("is_in_overlay") and w["id"] != window["id"]]
        found = [ws for ws in workspaces_on(workspaces, output) if ws["id"] != without]
        return found, [
            {"idx": n, "name": ws.get("name"), "ids": [w["id"] for w in members if w.get("workspace_id") == ws["id"]]}
            for n, ws in enumerate(found, start=1)
        ]

    found, rows = live()
    idx, is_new = workspace_position(places, pi, rows, claims)
    # Niri は各モニターの最後に必ず空のワークスペースを置く。
    target = found[-1] if is_new else found[idx - 1]
    if window.get("is_in_overlay") or window.get("workspace_id") != target["id"]:
        niri.action("MoveWindowToWorkspace", window_id=window["id"], reference={"Id": target["id"]}, focus=False)
    if is_new:
        idx, _ = workspace_position(places, pi, live(without=target["id"])[1], claims)
        niri.action("MoveWorkspaceToIndex", index=idx, reference={"Id": target["id"]})


def set_floating(niri, slot, window):
    wid = window["id"]
    if slot["col"] is not None:
        if not is_tiled(window):
            niri.action("MoveWindowToTiling", id=wid)
        return
    if is_tiled(window):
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


def place_window(niri, places, claims, group):
    """記録で同じ列の (slot, ウィンドウ id) の並び group を、先頭から置き、置いた数を返す。

    group がすでに1つの列になっていれば、崩さずに列ごと動かす。操作はすべてウィンドウの id で指定するので、
    フォーカスも、オーバーレイの開閉も変えない。
    """
    slot, wid = group[0]
    claims[wid] = slot
    place = places[slot["place"]]
    window = find_window(niri.windows(), wid)
    if window is None:
        return 1
    if not is_overlay_place(place):
        send_to_workspace(niri, places, claims, slot["place"], window)
    elif not window.get("is_in_overlay") or window.get("overlay_output") != place["output"]:
        niri.action("MoveWindowToOverlay", window_id=wid, output=place["output"], focus=False)
    set_floating(niri, slot, window)
    if slot["col"] is None:
        return 1

    windows = niri.windows()
    window = find_window(windows, wid)
    if window is None:
        return 1
    columns = live_columns(neighbors(window, windows))
    unit = [w for _, w in group]
    if unit not in columns:
        unit = [wid]
    claims.update((w, s) for s, w in group[: len(unit)])
    wanted = [rest for ids in columns if (rest := [w for w in ids if w not in unit])]
    ci, ri = column_position(slot, wanted, claims)
    if ri is None:
        wanted.insert(ci, unit)
    else:
        wanted[ci][ri:ri] = unit
    if wanted != columns:
        if unit not in columns:
            niri.action("ConsumeOrExpelWindowRight", id=wid)
        niri.action("MoveColumnToIndex", window_id=wid, index=ci + (1 if ri is None else 2), focus=True)
        if ri is not None:
            # 左の列に入れると一番下になるので、下に来るウィンドウを順に出し入れする。
            niri.action("ConsumeOrExpelWindowLeft", id=wid)
            for below in wanted[ci][ri + 1 :]:
                niri.action("ConsumeOrExpelWindowRight", id=below)
                niri.action("ConsumeOrExpelWindowLeft", id=below)

    saved = place["columns"][slot["col"]]
    niri.action("SetColumnDisplay", window_id=wid, display="Tabbed" if saved.get("display") == "tabbed" else "Normal")
    niri.action("SetWindowWidth", id=wid, change={"SetFixed": int(saved["width"])})
    for w in wanted[ci]:
        # 列にウィンドウが増えると、ほかのウィンドウの高さも変わる。
        height = claims[w]["win"].get("height") if w in claims else None
        if height:
            niri.action("SetWindowHeight", id=w, change={"SetFixed": int(height)})
    return len(unit)


def put_in_layer(niri, wid, overlay):
    """位置の記録が無いウィンドウを、いまのモニターのまま、開いていたときの層へ移す。"""
    window = find_window(niri.windows(), wid)
    if window is None or bool(window.get("is_in_overlay")) == overlay:
        return
    workspaces = niri.workspaces()
    output, _ = live_place(window, {ws["id"]: ws for ws in workspaces})
    if overlay:
        niri.action("MoveWindowToOverlay", window_id=wid, output=output, focus=False)
    else:
        active = next(ws for ws in workspaces_on(workspaces, output) if ws["is_active"])
        niri.action("MoveWindowToWorkspace", window_id=wid, reference={"Id": active["id"]}, focus=False)


def place_all(niri, places, slots, assigned):
    """assigned のウィンドウを記録どおりに並べ、{ウィンドウ id: slot} を返す。"""
    claims = {}
    pairs = [(slot, wid) for slot, wid in zip(slots, assigned) if wid is not None]
    for _, group in itertools.groupby(pairs, key=lambda p: (p[0]["place"], p[0]["col"])):
        group = list(group)
        while group:
            group = group[place_window(niri, places, claims, group) :]
    return claims


class Session:
    """記録の置き場所と、そこへ戻したウィンドウ（claims）、まだ開いていない記録（pending）。

    pending はウィンドウが開くまで持ち続け、保存にも書き足す。何分遅れて開いても元の位置に入り、
    開かないままログアウトしても記録が消えない。
    """

    def __init__(self):
        self.outputs = None
        self.topology = None
        self.places = []
        self.claims = {}
        self.pending = []
        self.seen = set()
        self.excluded = set()

    def start(self, niri, state, skip):
        """前回開いていたアプリのうち足りないものを起動し、すでに開いているウィンドウを並べる。"""
        self.load_places(niri, state)
        slots = slots_of(self.places)
        # open_windows を書く前の版のファイルでは、いまの組の記録にあるものを、開いていたとみなす。
        if "open_windows" in state:
            slots = slots_for(state["open_windows"], slots)
        windows = niri.windows()
        self.seen = {w["id"] for w in windows}
        assigned = assign(self.places, slots, windows, niri.workspaces())
        self.pending = spawn_missing(niri, [slot for slot, wid in zip(slots, assigned) if wid is None], skip)
        positioned = [None if slot["place"] is None else wid for slot, wid in zip(slots, assigned)]
        self.claims = place_all(niri, self.places, slots, positioned)
        for slot, wid in zip(slots, assigned):
            if wid is not None and slot["place"] is None:
                self.put_unpositioned(niri, slot, wid)

    def load_places(self, niri, state):
        outputs = niri.outputs()
        self.outputs = set(enabled_outputs(outputs))
        self.topology = live_topology(outputs)
        self.places = topology_places(state, outputs)

    def put_unpositioned(self, niri, slot, wid):
        put_in_layer(niri, wid, slot["overlay"])
        self.excluded.add(wid)

    def unplaced(self, windows):
        """記録に合うウィンドウが、まだ位置に戻していないものの中にあれば、戻していないものをすべて返す。"""
        found = [w for w in windows if w["id"] not in self.claims and w["id"] not in self.excluded]
        return found if any(matches(slot["win"], w) for slot in self.pending for w in found) else []

    def update(self, niri, windows):
        """開いたウィンドウのうち、記録にあるものを元の位置へ戻す。"""
        self.claims = {wid: slot for wid, slot in self.claims.items() if wid in windows}
        self.seen |= {wid for wid, w in windows.items() if w.get("app_id") and not is_transient(w)}
        opened = self.unplaced([w for _, w in sorted(windows.items())])
        if not opened:
            return
        assigned = assign(self.places, self.pending, opened, niri.workspaces())
        found = [(slot, wid) for slot, wid in zip(self.pending, assigned) if wid is not None]
        self.pending = [slot for slot, wid in zip(self.pending, assigned) if wid is None]
        for slot, wid in found:
            if slot["place"] is None:
                self.put_unpositioned(niri, slot, wid)
            else:
                place_window(niri, self.places, self.claims, [(slot, wid)])

    def follow_outputs(self, niri, state):
        """モニターの組が変わったあと、いまの組の記録に切り替え、オーバーレイだけを並べ直す。

        通常のワークスペースは、Niri がモニターを外すと別のモニターへ移し、つなぎ直すと元のモニターへ戻す。
        オーバーレイは外したモニターの分が残りのモニターへ1列ずつ移され、つなぎ直しても戻らない。
        """
        self.load_places(niri, state)
        slots = slots_of(self.places)
        windows = niri.windows()
        # 切り替える前から開いているウィンドウは、使っている場所に残す。切り替えの途中で開いたものは update が置く。
        settled = [w for w in windows if w["id"] in self.seen]
        self.excluded = {w["id"] for w in settled}
        assigned = assign(self.places, slots, settled, niri.workspaces(), same_layer=True)
        self.pending = slots_for(
            [open_window(slot["win"], slot["overlay"]) for slot in self.pending],
            [slot for slot, wid in zip(slots, assigned) if wid is None],
        )
        self.claims = {wid: slot for slot, wid in zip(slots, assigned) if wid is not None}
        overlay = [p for p in self.places if is_overlay_place(p)]
        if any(
            without_ids(arrange([w for w in windows if w.get("is_in_overlay") and w.get("overlay_output") == p["output"]]))
            != {"columns": p["columns"], "floating": p["floating"]}
            for p in overlay
        ):
            in_overlay = [wid if slot["overlay"] else None for slot, wid in zip(slots, assigned)]
            self.claims.update(place_all(niri, self.places, slots, in_overlay))


def cmd_save(args, config):
    with contextlib.closing(Niri(socket_path())) as niri:
        save_state(niri, args.state)
    return 0


def cmd_restore(args, config):
    """いまのウィンドウを並べ直し、足りないアプリを起動して、開いたものから置く。"""
    path = socket_path()
    state = load_state(args.state)
    skip = set(config["skip_spawn_apps"])
    with contextlib.closing(Niri(path)) as niri:
        session = Session()
        session.start(niri, state, skip)
        # ここで起動しなかったアプリは、いつ開くか分からないので待たない。
        session.pending = [s for s in session.pending if s["win"]["app_id"] not in skip]
        if not session.pending:
            return 0
        log("起動したアプリが開くのを待っています（Ctrl+C で終えても、開いた分はそのまま残ります）")
        with contextlib.closing(EventStream(path)) as stream:
            while session.pending and stream.read(3600) is not None:
                if stream.windows is not None:
                    session.update(niri, stream.windows)
    return 0


def niri_alive(path):
    try:
        Niri(path).close()
        return True
    except OSError:
        return False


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


def wait_for_outputs(path, settle):
    """モニターの組が settle 秒変わらなくなるまで待つ。

    kanshi は起動後に最初のプロファイルを当てる。その前の組の位置に置くと、通常のワークスペースは組が変わっても並べ直さないので、
    そのまま残る。
    """
    names = None
    stable_since = time.monotonic()
    while True:
        current = enabled_names(path)
        if current is None and not niri_alive(path):
            return
        if not current or current != names:
            names = current
            stable_since = time.monotonic()
        elif time.monotonic() - stable_since >= settle:
            return
        time.sleep(min(settle, 0.1))


def follow(path, state_path, session, debounce, topology_settle):
    """Niri が終わるまで、開いたウィンドウを元の位置へ戻し、変化を保存し続ける。"""
    while True:
        try:
            stream = EventStream(path)
        except OSError:
            return
        try:
            outputs = session.outputs
            # (時刻, "save" か "topology")。構成が変わったら保存を取り消す。整列前に保存すると、
            # Niri が寄せ集めたオーバーレイでその構成の記録を上書きしてしまう。
            due = None
            while True:
                if due is not None and due[0] <= time.monotonic():
                    kind = due[1]
                    due = None
                    with contextlib.closing(Niri(path)) as niri:
                        if kind == "save":
                            save_state(niri, state_path, session)
                        # 有効なモニターが無い（切り替えの途中）ときは、次の変化を待つ。
                        elif enabled_outputs(niri.outputs()):
                            session.follow_outputs(niri, load_state(state_path))
                            session.update(niri, stream.windows)
                            due = (time.monotonic() + debounce, "save")
                    continue
                events = stream.read(3600 if due is None else due[0] - time.monotonic())
                if events is None:
                    break
                for event in events:
                    names = workspace_outputs(event)
                    if names is None:
                        continue
                    if outputs is not None and names != outputs:
                        due = (time.monotonic() + topology_settle, "topology")
                    outputs = names
                if due is not None and due[1] == "topology":
                    continue
                if any(next(iter(e), None) in SAVE_EVENTS for e in events):
                    if outputs == session.outputs and stream.windows is not None:
                        with contextlib.closing(Niri(path)) as niri:
                            session.update(niri, stream.windows)
                    due = (time.monotonic() + debounce, "save")
        except (NiriError, OSError, ValueError) as exc:
            log(f"イベントの読み取りを続けられません: {exc}")
        finally:
            stream.close()
        if not niri_alive(path):
            return
        time.sleep(1)


def cmd_run(args, config):
    path = socket_path()
    wait_for_outputs(path, args.login_settle)
    session = Session()
    try:
        with contextlib.closing(Niri(path)) as niri:
            session.start(niri, load_state(args.state), set(config["skip_spawn_apps"]))
    except (NiriError, OSError) as exc:
        log(f"復元できませんでした: {exc}")
    follow(path, args.state, session, args.debounce, args.topology_settle)
    return 0


def main(argv):
    parser = argparse.ArgumentParser(prog="niri-session-restore")
    parser.add_argument("--state", type=pathlib.Path, default=None)
    parser.add_argument("--config")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("save", help="いまのウィンドウ配置を保存する")
    sub.add_parser("restore", help="保存した配置にウィンドウを並べ直し、足りないアプリを起動する")
    p_run = sub.add_parser("run", help="ログイン時に復元し、以後は変化を保存し続ける")
    p_run.add_argument("--debounce", type=float, default=2.0)
    p_run.add_argument("--topology-settle", type=float, default=0.5, help="モニター構成が変わってから並べ直すまで待つ秒数")
    p_run.add_argument("--login-settle", type=float, default=2.0, help="復元を始める前に、モニター構成が変わらないことを確かめる秒数")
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
