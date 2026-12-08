import importlib.util
import io
import json
import os
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock

SCRIPT_PATH = pathlib.Path(
    os.environ.get(
        "KANSHI_SWITCH_SCRIPT",
        str(pathlib.Path(__file__).resolve().parent.parent / "modules/home-manager/gui/kanshi-switch.py"),
    )
)
SPEC = importlib.util.spec_from_file_location("kanshi_switch", SCRIPT_PATH)
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


class Recorder:
    def __init__(self, results=None, on_wdisplays=None):
        self.calls = []
        self.results = results or {}
        self.on_wdisplays = on_wdisplays

    def __call__(self, argv, input_text=None, env=None):
        self.calls.append(list(argv))
        if argv == ["wdisplays", "--kanshi"] and self.on_wdisplays:
            self.on_wdisplays(pathlib.Path(env["WDISPLAYS_KANSHI_CONFIG"]), env)
        rc, out, err = self.results.get(tuple(argv), (0, "", ""))
        return subprocess.CompletedProcess(argv, rc, out, err)

    def commands(self, *prefixes):
        return [c for c in self.calls if any(c[: len(p)] == list(p) for p in prefixes)]


IS_ACTIVE = ("systemctl", "--user", "is-active", "--quiet", "kanshi.service")
STOP = ["systemctl", "--user", "stop", "kanshi.service"]
START = ["systemctl", "--user", "start", "kanshi.service"]
INACTIVE = {IS_ACTIVE: (3, "", "")}


class KanshiSwitchTest(unittest.TestCase):
    def setUp(self):
        env = mock.patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("XDG_RUNTIME_DIR", None)

    def use_runtime_dir(self, tmp):
        runtime = pathlib.Path(tmp) / "run"
        runtime.mkdir()
        os.environ["XDG_RUNTIME_DIR"] = str(runtime)
        return runtime / "kanshi"

    def write_config(self, tmp, text):
        cfg = pathlib.Path(tmp) / "config"
        cfg.write_text(text, encoding="utf-8")
        return cfg

    def run_main(self, recorder, *args):
        with mock.patch.object(MOD, "run_cmd", side_effect=recorder):
            return MOD.main(["kanshi-switch", *args])

    def test_parse_named_profiles_handles_anonymous_nested_quoted_and_include(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            extra = root / "extra.conf"
            extra.write_text(
                'profile "home desk" {\n'
                '    output "Dell" enable\n'
                "}\n"
                "profile extend {\n"
                "    output eDP-1 enable\n"
                "}\n",
                encoding="utf-8",
            )
            cfg = root / "config"
            cfg.write_text(
                "# comment line\n"
                "profile {\n"
                "    output * enable\n"
                "}\n"
                "profile extend {\n"
                '    output "BOE 123" {\n'
                "        mode 2256x1504\n"
                "    }\n"
                "}\n"
                "profile external-only {\n"
                '    output "BOE 123" disable\n'
                "}\n"
                f'include "{extra}"\n',
                encoding="utf-8",
            )
            self.assertEqual(
                MOD.parse_named_profiles(cfg),
                ["extend", "external-only", "home desk"],
            )

    def test_picker_switches_selected_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text(
                "profile extend {\n    output eDP-1 enable\n}\n"
                "profile external-only {\n    output eDP-1 disable\n}\n",
                encoding="utf-8",
            )
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append((list(argv), input_text))
                if argv == ["kanshictl", "status"]:
                    return subprocess.CompletedProcess(
                        argv, 0, json.dumps({"current_profile": "extend"}), ""
                    )
                if argv[0] == "fuzzel":
                    return subprocess.CompletedProcess(argv, 0, "1\n", "")
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg)])

            self.assertEqual(rc, 0)
            fuzzel_call = [c for c in calls if c[0][0] == "fuzzel"][0]
            self.assertIn("--select-index=0", fuzzel_call[0])
            self.assertIn("● extend  (現在・既定)", fuzzel_call[1])
            self.assertIn("○ external-only", fuzzel_call[1])
            self.assertIn("★ 起動時の既定を変更", fuzzel_call[1])
            self.assertIn(["kanshictl", "switch", "external-only"], [c[0] for c in calls])

    def test_picker_cancel_does_not_switch(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text("profile extend {\n    output eDP-1 enable\n}\n", encoding="utf-8")
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append(list(argv))
                if argv == ["kanshictl", "status"]:
                    return subprocess.CompletedProcess(argv, 0, "{}", "")
                if argv[0] == "fuzzel":
                    return subprocess.CompletedProcess(argv, 2, "", "")
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg)])

            self.assertEqual(rc, 0)
            self.assertFalse(any(c[:2] == ["kanshictl", "switch"] for c in calls))

    def test_status_json_outputs_profiles_and_current(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text(
                "profile desk {\n    output DP-3 enable\n}\n"
                "profile movie {\n    output HDMI-A-1 enable\n}\n",
                encoding="utf-8",
            )

            def fake_run(argv, input_text=None, env=None):
                if argv == ["kanshictl", "status"]:
                    return subprocess.CompletedProcess(
                        argv, 0, json.dumps({"current_profile": "movie"}), ""
                    )
                return subprocess.CompletedProcess(argv, 0, "", "")

            buf = io.StringIO()
            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run), mock.patch("sys.stdout", buf):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--status-json"])

            self.assertEqual(rc, 0)
            self.assertEqual(
                json.loads(buf.getvalue()),
                {"profiles": ["desk", "movie"], "current": "movie", "default": "desk", "kanshi_ok": True},
            )

    def test_create_without_kanshi_service_appends_profile_and_switches(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text("# header\n\nprofile desk {\n\toutput DP-3 enable\n}\n", encoding="utf-8")
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append((list(argv), env))
                if argv == ["wdisplays", "--kanshi"]:
                    draft_path = pathlib.Path(env["WDISPLAYS_KANSHI_CONFIG"])
                    first_path_dir = pathlib.Path(env["PATH"].split(":")[0])
                    self.assertTrue((first_path_dir / "kanshictl").is_file())
                    draft_path.write_text(
                        'profile {\n\toutput "Sony VPL-HW20 0x01010101" enable mode 1920x1080@60.000Hz position 0,0 scale 1 transform normal\n}\n',
                        encoding="utf-8",
                    )
                if tuple(argv) == IS_ACTIVE:
                    return subprocess.CompletedProcess(argv, 3, "", "")
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--create", "movie"])

            self.assertEqual(rc, 0)
            saved = cfg.read_text(encoding="utf-8")
            self.assertIn("profile desk {\n", saved)
            self.assertIn("profile movie {\n", saved)
            self.assertIn('output "Sony VPL-HW20 0x01010101" enable', saved)
            cmd_list = [c[0] for c in calls]
            self.assertIn(["kanshictl", "reload"], cmd_list)
            self.assertIn(["kanshictl", "switch", "movie"], cmd_list)

    def test_create_rejects_duplicate_name(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text("profile desk {\n\toutput DP-3 enable\n}\n", encoding="utf-8")
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append(list(argv))
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--create", "desk"])

            self.assertEqual(rc, 1)
            self.assertFalse(any(c[0] == "wdisplays" for c in calls))

    def test_edit_without_kanshi_service_replaces_only_target_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text(
                "# header\n\n"
                "profile desk {\n\toutput DP-3 enable\n}\n\n"
                "profile movie {\n\toutput HDMI-A-1 disable\n}\n",
                encoding="utf-8",
            )
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append(list(argv))
                if argv == ["wdisplays", "--kanshi"]:
                    draft = pathlib.Path(env["WDISPLAYS_KANSHI_CONFIG"])
                    self.assertIn("profile movie {", draft.read_text(encoding="utf-8"))
                    draft.write_text("profile movie {\n\toutput HDMI-A-1 enable\n}\n", encoding="utf-8")
                if tuple(argv) == IS_ACTIVE:
                    return subprocess.CompletedProcess(argv, 3, "", "")
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--edit", "movie"])

            self.assertEqual(rc, 0)
            saved = cfg.read_text(encoding="utf-8")
            self.assertIn("profile desk {\n\toutput DP-3 enable\n}\n", saved)
            self.assertIn("profile movie {\n\toutput HDMI-A-1 enable\n}\n", saved)
            self.assertNotIn("HDMI-A-1 disable", saved)
            self.assertIn(["kanshictl", "reload"], calls)
            self.assertIn(["kanshictl", "switch", "movie"], calls)

    def test_delete_removes_only_target_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text(
                "# header\n\n"
                "profile desk {\n\toutput DP-3 enable\n}\n\n"
                "profile movie {\n\toutput HDMI-A-1 enable\n}\n",
                encoding="utf-8",
            )
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append(list(argv))
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--delete", "desk"])

            self.assertEqual(rc, 0)
            saved = cfg.read_text(encoding="utf-8")
            self.assertNotIn("profile desk", saved)
            self.assertIn("profile movie {\n\toutput HDMI-A-1 enable\n}\n", saved)
            self.assertIn(["kanshictl", "reload"], calls)

    def test_set_default_moves_profile_to_top_preserving_header(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text(
                "# header comment\n\n"
                "profile desk {\n\toutput DP-3 enable\n}\n\n"
                "profile draw {\n\toutput DP-2 enable\n}\n\n"
                "profile movie {\n\toutput HDMI-A-1 enable\n}\n",
                encoding="utf-8",
            )
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append(list(argv))
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--set-default", "movie"])

            self.assertEqual(rc, 0)
            saved = cfg.read_text(encoding="utf-8")
            self.assertTrue(saved.startswith("# header comment\n\nprofile movie {\n"))
            self.assertEqual(MOD.parse_local_named_profiles(cfg), ["movie", "desk", "draw"])
            self.assertIn(["kanshictl", "reload"], calls)

    def test_set_default_noop_when_already_first(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            original = "# header\n\nprofile desk {\n\toutput DP-3 enable\n}\n\nprofile movie {\n\toutput HDMI-A-1 enable\n}\n"
            cfg.write_text(original, encoding="utf-8")
            calls = []

            def fake_run(argv, input_text=None, env=None):
                calls.append(list(argv))
                return subprocess.CompletedProcess(argv, 0, "", "")

            with mock.patch.object(MOD, "run_cmd", side_effect=fake_run):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--set-default", "desk"])

            self.assertEqual(rc, 0)
            self.assertEqual(cfg.read_text(encoding="utf-8"), original)
            self.assertNotIn(["kanshictl", "reload"], calls)

    def test_list_option_outputs_named_profiles(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "config"
            cfg.write_text(
                "profile desk {\n    output DP-1 enable\n}\n"
                "profile laptop {\n    output eDP-1 enable\n}\n",
                encoding="utf-8",
            )
            buf = io.StringIO()
            with mock.patch("sys.stdout", buf):
                rc = MOD.main(["kanshi-switch", "--config", str(cfg), "--list"])
            self.assertEqual(rc, 0)
            self.assertEqual(buf.getvalue().splitlines(), ["desk", "laptop"])

    def test_status_parses_plain_text_current_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = self.write_config(tmp, "profile desk {\n\toutput DP-3 enable\n}\n")
            for stdout, expected in (("Current profile: desk\n", "desk"), ("Current profile: (none)\n", "")):
                with self.subTest(stdout=stdout):
                    rec = Recorder({("kanshictl", "status"): (0, stdout, "")})
                    buf = io.StringIO()
                    with mock.patch("sys.stdout", buf):
                        self.assertEqual(self.run_main(rec, "--config", str(cfg), "--status-json"), 0)
                    payload = json.loads(buf.getvalue())
                    self.assertEqual(payload["current"], expected)
                    self.assertTrue(payload["kanshi_ok"])

    def test_switch_puts_profile_first_in_runtime_config_then_reloads(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = self.use_runtime_dir(tmp)
            original = "profile desk {\n\toutput DP-3 enable\n}\n\nprofile movie {\n\toutput HDMI-A-1 enable\n}\n"
            cfg = self.write_config(tmp, original)
            rec = Recorder()

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "movie"), 0)

            self.assertEqual(cfg.read_text(encoding="utf-8"), original)
            self.assertEqual(MOD.parse_local_named_profiles(runtime / "config"), ["movie", "desk"])
            self.assertEqual(
                rec.commands(("kanshictl",)),
                [["kanshictl", "reload"], ["kanshictl", "switch", "movie"]],
            )

    def test_switch_that_does_not_match_now_stays_selected_for_reconnect(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = self.use_runtime_dir(tmp)
            cfg = self.write_config(
                tmp, "profile desk {\n\toutput DP-3 enable\n}\nprofile movie {\n\toutput HDMI-A-1 enable\n}\n"
            )
            rec = Recorder({("kanshictl", "switch", "movie"): (1, "", "Profile does not match")})

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "movie"), 1)

            self.assertEqual(MOD.parse_local_named_profiles(runtime / "config")[0], "movie")
            notice = rec.commands(("notify-send",))[0]
            self.assertIn("一致する構成になったときに適用します", notice[-1])

            # 再読み込みや kanshi の再起動でも選択は失われない。
            self.assertEqual(self.run_main(Recorder(), "--config", str(cfg), "--sync-runtime"), 0)
            self.assertEqual(MOD.parse_local_named_profiles(runtime / "config")[0], "movie")

    def test_switch_without_runtime_dir_only_calls_kanshictl_switch(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = self.write_config(tmp, "profile desk {\n\toutput DP-3 enable\n}\n")
            rec = Recorder()

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "desk"), 0)

            self.assertEqual(rec.commands(("kanshictl",)), [["kanshictl", "switch", "desk"]])

    def test_sync_runtime_drops_selection_missing_from_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = self.use_runtime_dir(tmp)
            original = "profile desk {\n\toutput DP-3 enable\n}\nprofile movie {\n\toutput HDMI-A-1 enable\n}\n"
            cfg = self.write_config(tmp, original)
            runtime.mkdir()
            (runtime / "selected").write_text("gone\n", encoding="utf-8")
            rec = Recorder()

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "--sync-runtime"), 0)

            self.assertEqual((runtime / "config").read_text(encoding="utf-8"), original)
            self.assertFalse((runtime / "selected").exists())
            self.assertEqual(rec.calls, [])

    def test_quiet_reload_syncs_runtime_config_without_notification(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = self.use_runtime_dir(tmp)
            cfg = self.write_config(tmp, "profile desk {\n\toutput DP-3 enable\n}\n")
            rec = Recorder()

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "--reload", "--quiet"), 0)

            self.assertEqual((runtime / "config").read_text(encoding="utf-8"), cfg.read_text(encoding="utf-8"))
            self.assertEqual(rec.calls, [["kanshictl", "reload"]])

    def test_delete_selected_profile_clears_selection(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = self.use_runtime_dir(tmp)
            cfg = self.write_config(
                tmp, "profile desk {\n\toutput DP-3 enable\n}\n\nprofile movie {\n\toutput HDMI-A-1 enable\n}\n"
            )
            self.assertEqual(self.run_main(Recorder(), "--config", str(cfg), "movie"), 0)
            rec = Recorder()

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "--delete", "movie"), 0)

            self.assertFalse((runtime / "selected").exists())
            self.assertEqual(MOD.parse_local_named_profiles(runtime / "config"), ["desk"])
            self.assertIn(["kanshictl", "reload"], rec.calls)

    def test_create_pauses_kanshi_service_while_wdisplays_runs(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = self.use_runtime_dir(tmp)
            cfg = self.write_config(tmp, "profile desk {\n\toutput DP-3 enable\n}\n")

            def apply(draft, env):
                draft.write_text("profile {\n\toutput HDMI-A-1 enable\n}\n", encoding="utf-8")

            rec = Recorder(on_wdisplays=apply)
            self.assertEqual(self.run_main(rec, "--config", str(cfg), "--create", "movie"), 0)

            self.assertEqual(
                rec.commands(("systemctl",), ("wdisplays",)),
                [list(IS_ACTIVE), STOP, ["wdisplays", "--kanshi"], START],
            )
            self.assertEqual(MOD.parse_local_named_profiles(cfg), ["desk", "movie"])
            self.assertEqual(MOD.parse_local_named_profiles(runtime / "config"), ["movie", "desk"])
            # 再開した kanshi が実効設定の先頭を適用するので、旧プロファイルへ戻す reload や switch を挟まない。
            self.assertEqual(rec.commands(("kanshictl",)), [])

    def test_create_cancel_restarts_kanshi_service(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.use_runtime_dir(tmp)
            original = "profile desk {\n\toutput DP-3 enable\n}\n"
            cfg = self.write_config(tmp, original)
            rec = Recorder()

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "--create", "movie"), 0)

            self.assertEqual(cfg.read_text(encoding="utf-8"), original)
            self.assertEqual(rec.commands(("systemctl",))[-1], START)

    def test_edit_restarts_kanshi_service_when_wdisplays_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.use_runtime_dir(tmp)
            cfg = self.write_config(tmp, "profile desk {\n\toutput DP-3 enable\n}\n")

            def crash(draft, env):
                raise OSError("wdisplays crashed")

            rec = Recorder(on_wdisplays=crash)
            with self.assertRaises(OSError):
                self.run_main(rec, "--config", str(cfg), "--edit", "desk")

            self.assertEqual(rec.commands(("systemctl",))[-1], START)

    def test_wdisplays_leaves_inactive_kanshi_service_stopped(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.use_runtime_dir(tmp)
            cfg = self.write_config(tmp, "profile desk {\n\toutput DP-3 enable\n}\n")
            rec = Recorder(INACTIVE)

            self.assertEqual(self.run_main(rec, "--config", str(cfg), "--create", "movie"), 0)

            self.assertEqual(rec.commands(("systemctl",)), [list(IS_ACTIVE)])


if __name__ == "__main__":
    unittest.main()
