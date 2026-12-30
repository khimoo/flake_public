"""Niri の GPU だけで描いているのに、local.gui_apps で compositor を選んでいないアプリを通知する。

--config の JSON:
  main_render, compositor_render  描画ノードの by-path のパス
  allowed_packages                compositor を選んだアプリのパッケージの名前
  allowed_programs                Niri の GPU で動いてよいプログラムの名前
"""

import argparse
import json
import os
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

LAUNCHERS = {"systemd", "niri", "kitty"}
GENERIC_BINARIES = {"electron", "bwrap", "bash", "sh"}


@dataclass(frozen=True)
class Process:
    pid: int
    parent: int
    start: str
    exe: str
    args: tuple[str, ...]

    @property
    def key(self):
        """PID は使い回されるので、起動時刻と組にする。"""
        return f"{self.pid}:{self.start}"

    @property
    def program(self):
        """nixpkgs のラッパーは、本体を .<名前>-wrapped に改名する。"""
        return re.sub(r"^\.(.+)-wrapped_*$", r"\1", os.path.basename(self.exe))


def package_of(path):
    """/nix/store/<hash>-<名前>-<版>/... の名前。switch の前から動いているアプリは、hash と版が違う。"""
    match = re.match(r"/nix/store/[^/-]+-([^/]+?)(?:-\d[^/]*)?/", path)
    return match and match.group(1)


def read_process(proc, pid):
    root = proc / str(pid)
    try:
        stat = (root / "stat").read_text()
        cmdline = (root / "cmdline").read_bytes().decode(errors="replace")
        exe = os.readlink(root / "exe")
    except OSError:
        return None
    # comm は空白と括弧を含みうるので、最後の ")" の後ろから数える。
    fields = stat.rpartition(")")[2].split()
    # Chromium は自分の引数を、空白でつないだ1つの文字列に書き換える。
    args = tuple(cmdline.replace("\0", " ").split())
    return Process(pid, int(fields[1]), fields[19], exe, args)


def open_files(proc, pid):
    files = set()
    try:
        for fd in os.scandir(proc / str(pid) / "fd"):
            try:
                files.add(os.readlink(fd.path))
            except OSError:
                continue
    except OSError:
        pass
    return files


def ancestry(proc, process):
    chain = []
    while process:
        chain.append(process)
        process = read_process(proc, process.parent) if process.parent else None
    return chain


def is_allowed_leaf_program(process, config):
    # アプリはどれも niri の子なので、プログラムの名前は親に遡って調べない。
    return process.program in config["allowed_programs"]


def is_allowed_app_ancestry(chain, config):
    # t3code-desktop のように、別の名前のパッケージを起動するアプリは、包んだときの引数で見分ける。
    override = f"--render-node-override={config['compositor_render']}"
    return any(
        override in process.args
        or any(package_of(path) in config["allowed_packages"] for path in (process.exe, *process.args))
        for process in chain
    )


def allowed(chain, config):
    return is_allowed_leaf_program(chain[0], config) or is_allowed_app_ancestry(chain, config)


def app_of(chain):
    app = chain[:1]
    for process in chain[1:]:
        if process.program in LAUNCHERS:
            break
        app.append(process)
    root = app[-1]
    for process in reversed(app):
        if process.program not in GENERIC_BINARIES:
            return root, process.program
    # nixpkgs の Electron アプリは、共通の electron にアプリの store のパスを渡す。
    packages = [package_of(path) for path in root.args if package_of(path) not in (None, package_of(root.exe))]
    return root, packages[0] if packages else root.program


def find_leaks(proc, config):
    main = os.path.realpath(config["main_render"])
    compositor = os.path.realpath(config["compositor_render"])
    leaks = {}
    for entry in proc.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            if entry.stat().st_uid != os.getuid():
                continue
        except OSError:
            continue
        files = open_files(proc, entry.name)
        if compositor not in files or main in files:
            continue
        process = read_process(proc, int(entry.name))
        if process is None:
            continue
        chain = ancestry(proc, process)
        if not allowed(chain, config):
            root, name = app_of(chain)
            leaks[root.key] = (root.pid, name)
    return leaks


def is_running(proc, key):
    process = read_process(proc, int(key.partition(":")[0]))
    return process is not None and process.key == key


def audit(proc, config, state, notify):
    following = {key: "notified" for key, phase in state.items() if phase == "notified" and is_running(proc, key)}
    for key, (pid, name) in find_leaks(proc, config).items():
        if following.get(key) == "notified":
            continue
        # アプリは起動中に GPU を調べるためだけにノードを開くので、続けて2回見つけたら通知する。
        if key in state:
            following[key] = "notified"
            notify(pid, name)
        else:
            following[key] = "seen"
    return following


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--state-file", type=Path, required=True)
    parser.add_argument("--notify-send", default="notify-send")
    parser.add_argument("--proc-root", type=Path, default=Path("/proc"))
    args = parser.parse_args()

    config = json.loads(args.config.read_text())
    if not (os.path.exists(config["main_render"]) and os.path.exists(config["compositor_render"])):
        return

    def notify(pid, name):
        subprocess.run(
            [
                args.notify_send,
                "--app-name=GPU Audit",
                f"{name} が Niri の GPU で描いています",
                f"PID {pid}。local.gui_apps の登録と gpu を確かめる（docs/howtouse/gui-apps.md）",
            ],
            check=True,
        )

    state = json.loads(args.state_file.read_text()) if args.state_file.exists() else {}
    following = audit(args.proc_root, config, state, notify)
    temporary = args.state_file.with_suffix(".tmp")
    temporary.write_text(json.dumps(following))
    temporary.replace(args.state_file)


if __name__ == "__main__":
    main()
