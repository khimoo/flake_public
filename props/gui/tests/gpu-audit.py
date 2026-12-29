"""Run the GPU audit against a fake /proc and a fake notify-send."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = os.environ["GPU_AUDIT_SCRIPT"]
ELECTRON = "/nix/store/eeee-electron-1/libexec/electron/electron"


class GpuAudit(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = Path(directory.name).resolve()
        (self.dir / "proc").mkdir()
        self.nodes = {}
        for name, device in (("main", "renderD128"), ("compositor", "renderD129")):
            (self.dir / device).touch()
            (self.dir / name).symlink_to(device)
            self.nodes[name] = self.dir / device
        (self.dir / "config.json").write_text(
            json.dumps(
                {
                    "main_render": str(self.dir / "main"),
                    "compositor_render": str(self.dir / "compositor"),
                    "allowed_packages": ["slack"],
                    "allowed_programs": ["niri", "Xwayland"],
                }
            )
        )
        notify = self.dir / "notify-send"
        notify.write_text(f'#!{sys.executable}\nimport sys\nopen("{self.dir}/sent", "a").write(sys.argv[2] + "\\n")\n')
        notify.chmod(0o755)
        self.process(1, 0, "/nix/store/ssss-systemd-1/lib/systemd/systemd")
        self.process(10, 1, "/nix/store/nnnn-niri-1/bin/niri")

    def process(self, pid, parent, exe, *args, gpus=(), start=100):
        root = self.dir / "proc" / str(pid)
        (root / "fd").mkdir(parents=True, exist_ok=True)
        (root / "stat").write_text(f"{pid} (a) b) S {parent} " + "0 " * 17 + f"{start} 0\n")
        (root / "cmdline").write_text("\0".join([exe, *args]) + "\0")
        (root / "exe").unlink(missing_ok=True)
        (root / "exe").symlink_to(exe)
        for fd in (root / "fd").iterdir():
            fd.unlink()
        for number, gpu in enumerate(gpus):
            (root / "fd" / str(number)).symlink_to(self.nodes[gpu])

    def electron(self, pid, *args, parent=10):
        """The main process holds the main GPU, and its GPU process renders on the compositor GPU.

        Chromium rewrites its arguments into one string joined by spaces."""
        self.process(pid, parent, ELECTRON, " ".join(args), gpus=["main"])
        self.process(pid + 1, pid, ELECTRON, "--type=zygote")
        self.process(pid + 2, pid + 1, ELECTRON, "--type=gpu-process", gpus=["compositor"])

    def audit(self):
        """The apps that one run notifies about."""
        subprocess.run(
            [
                sys.executable,
                SCRIPT,
                f"--config={self.dir}/config.json",
                f"--state-file={self.dir}/state.json",
                f"--notify-send={self.dir}/notify-send",
                f"--proc-root={self.dir}/proc",
            ],
            check=True,
        )
        sent = self.dir / "sent"
        lines = sent.read_text().splitlines() if sent.exists() else []
        sent.unlink(missing_ok=True)
        return [line.split()[0] for line in lines]

    def test_reports_an_unregistered_app_once_after_two_runs(self):
        self.electron(100, "--ozone-platform=wayland", "/nix/store/bbbb-notes-2/share/app.asar")
        self.assertEqual([self.audit() for _ in range(4)], [[], ["notes"], [], []])

    def test_accepts_processes_that_were_meant_to_be_there(self):
        self.process(100, 10, "/nix/store/kkkk-kitty-1/bin/.kitty-wrapped", gpus=["main", "compositor"])
        self.electron(200, "/nix/store/aaaa-slack-1.2/share/app.asar")
        self.process(300, 10, "/nix/store/xxxx-xwayland-1/bin/Xwayland", gpus=["compositor"])
        # T3 Code: the package starts a program of another package, so only the flag of the wrapper remains.
        self.electron(400, f"--render-node-override={self.dir}/compositor", "/nix/store/tttt-t3code-1-desktop/app.asar")
        self.assertEqual([self.audit() for _ in range(3)], [[], [], []])

    def test_ignores_a_short_probe_and_a_reused_pid(self):
        program = "/nix/store/pppp-probe-1/bin/probe"
        self.process(100, 10, program, gpus=["compositor"])
        self.assertEqual(self.audit(), [])
        self.process(100, 10, program)
        self.assertEqual(self.audit(), [])
        self.process(100, 10, program, gpus=["compositor"])
        self.assertEqual(self.audit(), [])
        self.process(100, 10, program, gpus=["compositor"], start=200)
        self.assertEqual(self.audit(), [])

    def test_does_nothing_without_the_second_gpu(self):
        self.electron(100, "/nix/store/bbbb-notes-2/share/app.asar")
        self.nodes["main"].unlink()
        self.assertEqual([self.audit(), self.audit()], [[], []])


if __name__ == "__main__":
    unittest.main()
