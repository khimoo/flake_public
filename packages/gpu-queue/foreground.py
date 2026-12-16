"""Foreground GPU users that take priority over the queue."""

import os
import subprocess


_PROC = "/proc"
_BLENDER_NAMES = (b"blender", b".blender-wrapped")
# Linux comm truncates executable names to 15 bytes.
_PROCESS_NAMES = tuple(name[:15] for name in (b"reaper", b"java", b"proton", *_BLENDER_NAMES))


def _matches(args: list[bytes]) -> bool:
    executable = os.path.basename(args[0])
    if executable in _BLENDER_NAMES:
        return True
    if executable == b"reaper":
        return (
            len(args) >= 5
            and args[1] == b"SteamLaunch"
            and args[2][:6].lower() == b"appid="
            and args[2][6:].isdigit()
            and args[3] == b"--"
            and bool(args[4])
        )
    if executable == b"java":
        return (
            len(args) >= 4
            and args[-3] == b"-cp"
            and args[-1] == b"org.prismlauncher.EntryPoint"
        )
    if executable.lstrip(b".").startswith(b"python"):
        args = args[1:]
    return (
        len(args) >= 3
        and os.path.basename(args[0]) == b"proton"
        and args[1] in (b"run", b"waitforexitandrun")
        and bool(args[2])
    )


def _process_active() -> bool:
    try:
        with os.scandir(_PROC) as processes:
            for process in processes:
                if not process.name.isdecimal():
                    continue
                try:
                    # comm is cheap to read. cmdline can fault in pages from the process.
                    with open(f"{process.path}/comm", "rb", buffering=0) as file:
                        name = file.read(16).removesuffix(b"\n")
                    if name not in _PROCESS_NAMES and not name.lstrip(b".").startswith(b"python"):
                        continue
                    # Prism puts the main class after a potentially long classpath.
                    limit = 256 * 1024 if name == b"java" else 4096
                    with open(f"{process.path}/cmdline", "rb", buffering=0) as file:
                        args = file.read(limit).rstrip(b"\0").split(b"\0")
                except OSError:
                    continue
                if _matches(args):
                    return True
    except OSError:
        pass
    return False


def _gamemode_active() -> bool:
    try:
        status = subprocess.run(
            ("gamemoded", "-s"),
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=0.05,
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    return status.returncode == 0 and status.stdout.strip() == b"gamemode is active"


def active() -> bool:
    return _process_active() or _gamemode_active()
