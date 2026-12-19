import fcntl
import json
import os
import pathlib
import subprocess
import sys
import time

APP_ID = "ng-draft"
TITLE = "ng-draft"
DEFAULT_GEOMETRY = "90x28"
LAUNCH_POLL_ATTEMPTS = 30
LAUNCH_POLL_INTERVAL = 0.05


def niri_msg(*args):
    result = subprocess.run(
        ["niri", "msg", *args],
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout


def runtime_dir():
    return pathlib.Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")


def state_path():
    return runtime_dir() / "niri-ng-draft.json"


def lock_path():
    return runtime_dir() / "niri-ng-draft.lock"


def draft_path():
    state_home = os.environ.get("XDG_STATE_HOME")
    base = pathlib.Path(state_home) if state_home else pathlib.Path.home() / ".local" / "state"
    return base / "ng-draft" / "draft.md"


def load_state(path):
    if not path.exists():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def save_state(path, state):
    if not state:
        path.unlink(missing_ok=True)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(state), encoding="utf-8")
    tmp.replace(path)


def find_draft_window(windows, saved_id=None):
    for w in windows:
        if w.get("app_id") == APP_ID:
            return w
    for w in windows:
        if w.get("app_id") == "ng" and w.get("title") == TITLE:
            return w
    if saved_id is not None:
        for w in windows:
            if w.get("id") == saved_id and w.get("app_id") in (APP_ID, "ng"):
                return w
    return None


def launch_ng(file_path):
    file_path.parent.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env["SDL_APP_ID"] = APP_ID
    subprocess.Popen(
        [
            "ng",
            "--geometry",
            DEFAULT_GEOMETRY,
            "--",
            "--cmd",
            f"set title titlestring={TITLE}",
            str(file_path),
        ],
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def sleep(seconds):
    time.sleep(seconds)


def wait_for_launched_window(existing_ids):
    for _ in range(LAUNCH_POLL_ATTEMPTS):
        windows = json.loads(niri_msg("--json", "windows"))
        found = find_draft_window(windows)
        if found is None:
            found = next(
                (
                    w
                    for w in windows
                    if w.get("id") not in existing_ids and w.get("app_id") in (APP_ID, "ng")
                ),
                None,
            )
        if found is not None:
            return found
        sleep(LAUNCH_POLL_INTERVAL)
    return None


def toggle():
    workspaces = json.loads(niri_msg("--json", "workspaces"))
    windows = json.loads(niri_msg("--json", "windows"))

    current = next((ws for ws in workspaces if ws.get("is_focused")), None)
    if current is None:
        return 0

    path = state_path()
    state = load_state(path)
    saved_id = state.get("window_id")
    draft = find_draft_window(windows, saved_id)

    if draft is None:
        existing_ids = {w["id"] for w in windows}
        launch_ng(draft_path())
        created = wait_for_launched_window(existing_ids)
        if created is None:
            save_state(path, {})
            return 0
        save_state(path, {"window_id": created["id"]})
        if not created.get("is_floating"):
            niri_msg("action", "move-window-to-floating", "--id", str(created["id"]))
        return 0

    wid = draft["id"]
    save_state(path, {"window_id": wid})

    cur_id = current["id"]
    cur_idx = current["idx"]
    cur_output = current.get("output") or ""

    if draft.get("workspace_id") == cur_id:
        if draft.get("is_focused"):
            # タイル化して横並びにしていた場合も、退避時はフローティングへ戻しておく。
            if not draft.get("is_floating"):
                niri_msg("action", "move-window-to-floating", "--id", str(wid))
            # 同じ出力の一番下にある空の動的ワークスペースへ退避する。
            same_output = [ws for ws in workspaces if (ws.get("output") or "") == cur_output]
            bottom = max(same_output, key=lambda ws: ws["idx"])
            stash_idx = bottom["idx"] if bottom["id"] != cur_id else cur_idx + 1
            niri_msg(
                "action",
                "move-window-to-workspace",
                "--window-id",
                str(wid),
                "--focus",
                "false",
                str(stash_idx),
            )
            return 0

        niri_msg("action", "focus-window", "--id", str(wid))
        return 0

    if not draft.get("is_floating"):
        niri_msg("action", "move-window-to-floating", "--id", str(wid))

    workspaces_by_id = {ws["id"]: ws for ws in workspaces}
    draft_ws = workspaces_by_id.get(draft.get("workspace_id"))
    draft_output = (draft_ws.get("output") or "") if draft_ws else ""
    if cur_output and draft_output and draft_output != cur_output:
        niri_msg("action", "move-window-to-monitor", "--id", str(wid), cur_output)

    niri_msg(
        "action",
        "move-window-to-workspace",
        "--window-id",
        str(wid),
        "--focus",
        "false",
        str(cur_idx),
    )
    niri_msg("action", "focus-window", "--id", str(wid))
    return 0


def main():
    lpath = lock_path()
    lpath.parent.mkdir(parents=True, exist_ok=True)
    with lpath.open("w", encoding="utf-8") as lock_file:
        try:
            fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        return toggle()


if __name__ == "__main__":
    sys.exit(main())
