import os
from pathlib import Path
import shlex
import shutil
import tempfile
import time
import unittest
from unittest.mock import patch

import foreground


class ForegroundTests(unittest.TestCase):
    def setUp(self):
        directory = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.proc = directory / "proc"
        self.proc.mkdir()
        self.bin = directory / "bin"
        self.bin.mkdir()
        self.sleep = shutil.which("sleep")
        self.shell = shutil.which("sh")
        self.enterContext(patch.object(foreground, "_PROC", self.proc))
        self.enterContext(patch.dict(os.environ, {"PATH": str(self.bin)}))

    def process(self, comm, *args, pid=100):
        path = self.proc / str(pid)
        path.mkdir(exist_ok=True)
        (path / "comm").write_bytes(comm + b"\n")
        (path / "cmdline").write_bytes(b"\0".join([*args, b""]))
        return path

    def gamemoded(self, script):
        path = self.bin / "gamemoded"
        path.write_text(f'#!{self.shell}\n[ "$1" = -s ] || exit 2\n{script}\n')
        path.chmod(0o700)

    def test_steam_launch_active_and_clears_when_the_process_exits(self):
        process = self.process(
            b"reaper", b"/home/test/Steam/steamrt64/reaper", b"SteamLaunch",
            b"AppId=1234", b"--", b"/game/native game",
        )
        self.assertTrue(foreground.active())
        shutil.rmtree(process)
        self.assertFalse(foreground.active())

    def test_proton_runner_active_without_reaper(self):
        for comm, args in (
            (b"python3.13", (b"/usr/bin/python3", b"/Steam/Proton 10/proton")),
            (b"proton", (b"/Steam/Proton 10/proton",)),
        ):
            with self.subTest(comm=comm):
                self.process(comm, *args, b"waitforexitandrun", b"/game/Windows Game.exe")
                self.assertTrue(foreground.active())

    def test_prism_java_active_with_a_long_classpath(self):
        classpath = b"/share/Prism Launcher/NewLaunch.jar:" + b"/game/library.jar:" * 512
        self.process(
            b"java", b"/jdk/bin/java", b"-Xmx4G", b"-cp", classpath,
            b"org.prismlauncher.EntryPoint",
        )
        self.assertTrue(foreground.active())

    def test_blender_active_with_native_and_nix_wrapped_executables(self):
        for comm, executable in (
            (b"blender", b"/usr/bin/blender"),
            (b".blender-wrappe", b"/nix/store/fake/bin/.blender-wrapped"),
            (b".blender-wrappe", b"/nix/store/fake/bin/blender"),
        ):
            with self.subTest(comm=comm, executable=executable):
                self.process(comm, executable, b"scene.blend")
                self.assertTrue(foreground.active())

    def test_idle_launchers_and_unrelated_processes_are_inactive(self):
        commands = (
            (b"steam", b"/Steam/steam", b"-silent"),
            (b"steamwebhelper", b"/Steam/steamwebhelper"),
            (b"prismlauncher", b"/bin/prismlauncher"),
            (b"java", b"java", b"-jar", b"minecraft-server.jar", b"org.prismlauncher.EntryPoint"),
            (b"reaper", b"/bin/reaper", b"SteamLaunch", b"AppId=abc", b"--", b"/test/game"),
            (b"reaper", b"/bin/reaper", b"SteamLaunch", b"AppId=1"),
            (b"python3", b"/bin/python3", b"proton", b"getcompatpath", b"/test"),
            (b"python3", b"python3", b"verify.py", b"/Steam/proton", b"run", b"/test"),
            (b"python3", b"python3", b"test.py", b"/usr/bin/blender"),
            (b"blender-helper", b"/bin/blender-helper"),
            (b"sh", b"sh", b"-c", b"reaper SteamLaunch AppId=1 -- /test/game"),
        )
        for pid, command in enumerate(commands, 100):
            self.process(*command, pid=pid)
        self.assertFalse(foreground.active())

    def test_vanished_and_unreadable_pids_do_not_mask_games(self):
        self.process(b"blender", pid=100)
        unreadable = self.process(b"reaper", pid=101)
        (unreadable / "cmdline").unlink()
        (unreadable / "cmdline").mkdir()
        vanished = self.process(b"java", pid=102)
        (vanished / "comm").unlink()
        self.assertFalse(foreground.active())
        self.process(b"blender", b"/usr/bin/blender", pid=103)
        self.assertTrue(foreground.active())

    def test_gamemode_status_and_exit_code(self):
        for output, exit_code, active in (
            ("gamemode is active", 0, True),
            ("gamemode is inactive", 0, False),
            ("error: gamemode is active", 0, False),
            ("gamemode is active", 1, False),
        ):
            with self.subTest(output=output, exit_code=exit_code):
                self.gamemoded(f"printf '%s\\n' {shlex.quote(output)}\nexit {exit_code}")
                self.assertIs(foreground.active(), active)

    def test_unavailable_proc_does_not_mask_gamemode(self):
        self.proc.rmdir()
        self.gamemoded("printf 'gamemode is active\\n'")
        self.assertTrue(foreground.active())

    def test_unresponsive_gamemode_returns_before_the_next_poll(self):
        self.gamemoded(f"exec {shlex.quote(self.sleep)} 5")
        start = time.monotonic()
        self.assertFalse(foreground.active())
        self.assertLess(time.monotonic() - start, 0.2)


if __name__ == "__main__":
    unittest.main()
