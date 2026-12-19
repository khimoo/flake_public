"""Run the Blender launcher against fake blender and gamemoded programs.

The fake blender records its pid, arguments and environment, then exits or
waits. A pidfd tracks the helper across exec and parent death.
"""
import configparser
import os
import select
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

PACKAGE = Path(sys.argv.pop(1)).resolve()
LAUNCHER = PACKAGE / "bin" / "blender"


def wait_for(path, timeout=10):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists() and path.read_text():
            return path.read_text()
        time.sleep(0.05)
    raise AssertionError(f"{path.name} was not written within {timeout}s")


class Launcher(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.env = {"PATH": os.environ["PATH"], "STUB_DIR": str(self.dir)}

    def run_blender(self, *args, mode="exit:0", **env):
        return subprocess.run(
            [LAUNCHER, *args],
            env={**self.env, "STUB_BLENDER": mode, **env},
            timeout=30,
        )

    def blender_args(self):
        return wait_for(self.dir / "blender.args").split("\0")[:-1]

    def blender_env(self):
        entries = wait_for(self.dir / "blender.env").split("\0")[:-1]
        return dict(e.split("=", 1) for e in entries)

    def test_selects_vulkan_by_default(self):
        self.run_blender("scene.blend")
        self.assertEqual(self.blender_args(), ["--gpu-backend", "vulkan", "scene.blend"])

    def test_keeps_a_gpu_backend_the_user_chose(self):
        self.run_blender("--gpu-backend", "opengl", "scene.blend")
        self.assertEqual(self.blender_args(), ["--gpu-backend", "opengl", "scene.blend"])

    def test_ignores_gpu_backend_given_to_python_scripts(self):
        self.run_blender("-b", "--python-expr", "pass", "--", "--gpu-backend")
        self.assertEqual(self.blender_args()[:2], ["--gpu-backend", "vulkan"])

    def test_loads_startup_scripts_and_keeps_the_users_script_paths(self):
        self.run_blender(BLENDER_SYSTEM_SCRIPTS="/user/scripts")
        paths = self.blender_env()["BLENDER_SYSTEM_SCRIPTS"].split(":")
        self.assertEqual(len(paths), 2)
        self.assertTrue((Path(paths[0]) / "startup").is_dir())
        self.assertEqual(paths[1], "/user/scripts")

    def test_requests_gamemode_for_a_helper_so_blender_keeps_all_cores(self):
        launcher = subprocess.Popen([LAUNCHER], env={**self.env, "STUB_BLENDER": "wait"})
        self.addCleanup(launcher.wait, 10)
        self.addCleanup(launcher.kill)
        self.assertEqual(wait_for(self.dir / "gamemoded.args"), "-r")
        self.assertNotEqual(wait_for(self.dir / "gamemoded.pid"), wait_for(self.dir / "blender.pid"))
        self.assertNotIn("gamemode", self.blender_env().get("LD_PRELOAD", ""))

    def watch_exit(self, name):
        fd = os.pidfd_open(int(wait_for(self.dir / name)))
        self.addCleanup(os.close, fd)
        poll = select.poll()
        poll.register(fd, select.POLLIN)
        return poll

    def test_skips_gamemode_if_blender_exits_before_setpriv(self):
        gate = self.dir / "arm"
        os.mkfifo(gate)
        fd = os.open(gate, os.O_RDWR)
        self.addCleanup(os.close, fd)
        self.assertEqual(self.run_blender(STUB_GAMEMODED="once").returncode, 0)
        helper = self.watch_exit("helper.pid")
        os.write(fd, b"go\n")
        self.assertTrue(helper.poll(10000))
        self.assertFalse((self.dir / "gamemoded.args").exists(), "orphan started gamemoded")

    def test_helper_exits_with_blender(self):
        with subprocess.Popen([LAUNCHER], env={**self.env, "STUB_BLENDER": "stdin"},
                              stdin=subprocess.PIPE) as launcher:
            try:
                helper = self.watch_exit("gamemoded.pid")
            finally:
                launcher.stdin.close()
            self.assertEqual(launcher.wait(timeout=10), 0)
            self.assertTrue(helper.poll(10000))

    def test_helper_exits_when_blender_is_killed(self):
        launcher = subprocess.Popen([LAUNCHER], env={**self.env, "STUB_BLENDER": "wait"})
        try:
            helper = self.watch_exit("gamemoded.pid")
        finally:
            launcher.kill()
            launcher.wait(timeout=10)
        self.assertTrue(helper.poll(10000))

    def test_runs_blender_when_gamemode_is_unavailable(self):
        result = self.run_blender("scene.blend", mode="exit:3", STUB_GAMEMODED="fail")
        self.assertEqual(result.returncode, 3)
        self.assertEqual(self.blender_args(), ["--gpu-backend", "vulkan", "scene.blend"])


class DesktopEntry(unittest.TestCase):
    def setUp(self):
        self.entry = configparser.ConfigParser(interpolation=None, strict=False)
        self.entry.optionxform = str
        self.entry.read(PACKAGE / "share" / "applications" / "blender.desktop")

    def test_opens_files_with_the_launcher(self):
        self.assertEqual(self.entry["Desktop Entry"]["Exec"], f"{LAUNCHER} %f")

    def test_offers_opengl_as_a_launch_action(self):
        self.assertIn("opengl", self.entry["Desktop Entry"]["Actions"].split(";"))
        self.assertEqual(
            self.entry["Desktop Action opengl"]["Exec"], f"{LAUNCHER} --gpu-backend opengl %f"
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
