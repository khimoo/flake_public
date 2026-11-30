import importlib.util
import json
import os
import pathlib
import tempfile
import unittest
from unittest import mock

SCRIPT_PATH = pathlib.Path(
    os.environ.get(
        "NG_DRAFT_SCRIPT",
        str(pathlib.Path(__file__).resolve().parent.parent / "modules/home-manager/gui/niri/ng-draft.py"),
    )
)
SPEC = importlib.util.spec_from_file_location("ng_draft", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


class NgDraftTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.runtime = pathlib.Path(self.tmp.name) / "runtime"
        self.state = pathlib.Path(self.tmp.name) / "state"
        self.runtime.mkdir()
        self.state.mkdir()
        self.env = mock.patch.dict(
            os.environ,
            {
                "XDG_RUNTIME_DIR": str(self.runtime),
                "XDG_STATE_HOME": str(self.state),
            },
        )
        self.env.start()
        self.addCleanup(self.env.stop)

    def run_toggle(self, workspaces, windows, after_launch_windows=None):
        calls = []
        launched = []
        windows_polls = [windows]
        if after_launch_windows is not None:
            windows_polls.extend(after_launch_windows)

        def fake_niri_msg(*args):
            calls.append(list(args))
            if args == ("--json", "workspaces"):
                return json.dumps(workspaces)
            if args == ("--json", "windows"):
                if len(windows_polls) > 1:
                    return json.dumps(windows_polls.pop(0))
                return json.dumps(windows_polls[0])
            return ""

        def fake_launch(path):
            launched.append(path)

        with (
            mock.patch.object(MOD, "niri_msg", side_effect=fake_niri_msg),
            mock.patch.object(MOD, "launch_ng", side_effect=fake_launch),
            mock.patch.object(MOD, "sleep", return_value=None),
        ):
            rc = MOD.toggle()
        self.assertEqual(rc, 0)
        return [c for c in calls if c[0] == "action"], launched

    def test_launch_ignores_regular_ng_and_floats_fallback(self):
        workspaces = [
            {"id": 1, "idx": 1, "output": "eDP-1", "is_focused": True},
        ]
        # 普段の ng . は app_id="ng" だがタイトルが異なるため下書きとして扱わない。
        existing = [
            {"id": 10, "app_id": "ng", "title": "flake_public - NVIM", "workspace_id": 1, "is_floating": False, "is_focused": True},
        ]
        after_launch = [
            existing
            + [
                {"id": 20, "app_id": "ng", "title": "ng-draft", "workspace_id": 1, "is_floating": False, "is_focused": True},
            ]
        ]

        actions, launched = self.run_toggle(workspaces, existing, after_launch_windows=after_launch)
        self.assertEqual(launched, [self.state / "ng-draft" / "draft.md"])
        self.assertEqual(actions, [["action", "move-window-to-floating", "--id", "20"]])
        self.assertEqual(MOD.load_state(MOD.state_path()), {"window_id": 20})

    def test_hide_focused_tiled_draft_restores_floating_first(self):
        workspaces = [
            {"id": 1, "idx": 1, "output": "eDP-1", "is_focused": True},
            {"id": 2, "idx": 2, "output": "eDP-1", "is_focused": False},
            {"id": 3, "idx": 3, "output": "eDP-1", "is_focused": False},
        ]
        windows = [
            {"id": 20, "app_id": "ng-draft", "title": "ng-draft", "workspace_id": 1, "is_floating": False, "is_focused": True},
        ]

        actions, launched = self.run_toggle(workspaces, windows)
        self.assertEqual(launched, [])
        self.assertEqual(
            actions,
            [
                ["action", "move-window-to-floating", "--id", "20"],
                ["action", "move-window-to-workspace", "--window-id", "20", "--focus", "false", "3"],
            ],
        )

    def test_focus_unfocused_draft_on_same_workspace(self):
        workspaces = [
            {"id": 1, "idx": 1, "output": "eDP-1", "is_focused": True},
        ]
        windows = [
            {"id": 20, "app_id": "ng-draft", "title": "ng-draft", "workspace_id": 1, "is_floating": True, "is_focused": False},
        ]

        actions, launched = self.run_toggle(workspaces, windows)
        self.assertEqual(launched, [])
        self.assertEqual(actions, [["action", "focus-window", "--id", "20"]])

    def test_summon_from_other_monitor_and_workspace(self):
        MOD.save_state(MOD.state_path(), {"window_id": 20})
        workspaces = [
            {"id": 1, "idx": 1, "output": "DP-1", "is_focused": False},
            {"id": 2, "idx": 2, "output": "DP-1", "is_focused": False},
            {"id": 10, "idx": 1, "output": "eDP-1", "is_focused": False},
            {"id": 11, "idx": 2, "output": "eDP-1", "is_focused": True},
        ]
        # タイトルが変わっていても saved_id で追跡を維持できる。
        windows = [
            {"id": 20, "app_id": "ng", "title": "other.md - NVIM", "workspace_id": 2, "is_floating": True, "is_focused": False},
        ]

        actions, launched = self.run_toggle(workspaces, windows)
        self.assertEqual(launched, [])
        self.assertEqual(
            actions,
            [
                ["action", "move-window-to-monitor", "--id", "20", "eDP-1"],
                ["action", "move-window-to-workspace", "--window-id", "20", "--focus", "false", "2"],
                ["action", "focus-window", "--id", "20"],
            ],
        )


if __name__ == "__main__":
    unittest.main()
