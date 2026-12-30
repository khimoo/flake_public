"""Run agent-sync against a temporary agent configuration checkout and home."""
from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

import yaml

SCRIPT = Path(sys.argv.pop(1)).read_text()
ENV_WITHOUT_PYTHONPATH = {name: value for name, value in os.environ.items() if name != "PYTHONPATH"}
MARKER = "# agent-sync が生成する。手で編集しない。"
WRAPPED_PLAMO = "command -v plamo-translate-hook >/dev/null || exit 0; exec plamo-translate-hook"
WRAPPED_CLAUDISH = "command -v claudish-hook >/dev/null || exit 0; exec claudish-hook"
WRAPPED_EITHER = f"if command -v claudish-hook >/dev/null; then exec claudish-hook; fi; {WRAPPED_PLAMO}"


def group(*commands, **fields):
    return fields | {"hooks": [{"type": "command", "command": command} for command in commands]}


class AgentSync(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name) / "home"
        self.root = self.home / "config"
        (self.root / "claude/profiles").mkdir(parents=True)
        (self.root / "codex").mkdir(parents=True)
        self.bin = self.home / ".local/share/agent-launchers/bin"
        self.settings = self.home / ".claude/settings.json"
        self.skills = self.home / ".local/share/agent-skills/claude"
        self.nix_settings = self.home / "nix-settings.json"
        self.write_nix({})

    def run_sync(self, *args, prelude="", hermes_enabled=False, **kwargs):
        script = SCRIPT.replace("@test-home@", str(self.home))
        for name, value in {"nix_settings_file": self.nix_settings, "hermes_enabled": int(hermes_enabled)}.items():
            script, found = re.subn(f"^{name}=.*$", f"{name}={value}", script, flags=re.MULTILINE)
            self.assertEqual(found, 1, name)
        script = prelude + script
        return subprocess.run(["bash", "-euo", "pipefail", "-c", script, "agent-sync", *args],
                              capture_output=True, text=True,
                              env=ENV_WITHOUT_PYTHONPATH | {"HOME": str(self.home)}, **kwargs)

    def write_nix(self, data):
        self.nix_settings.write_text(json.dumps(data))

    def write_source(self, data):
        (self.root / "claude/settings.json").write_text(json.dumps(data))

    def remove_checkout(self):
        for path in sorted(self.root.rglob("*"), reverse=True):
            path.rmdir()
        self.root.rmdir()

    def test_profiles_become_launchers_and_codex_links(self):
        (self.root / "claude/profiles/opus.json").write_text("{}")
        (self.root / "codex/astra.config.toml").write_text("")
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        claude = self.bin / "claude-opus"
        self.assertIn(f"--settings {self.root}/claude/profiles/opus.json", claude.read_text())
        self.assertTrue(os.access(claude, os.X_OK))
        codex = (self.bin / "codex-astra").read_text()
        self.assertIn("-codex-launch.py ", codex)
        self.assertNotIn(f"{self.root}/codex/launch.py", codex)
        self.assertIn(' astra "$@"', codex)
        link = self.home / ".codex/astra.config.toml"
        self.assertEqual(os.readlink(link), str(self.root / "codex/astra.config.toml"))

    def test_unsafe_profile_names_are_skipped(self):
        (self.root / "claude/profiles/opus; rm -rf x.json").write_text("{}")
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.bin.exists() and any(self.bin.iterdir()))
        self.assertIn("飛ばす", result.stderr)

    def test_removed_profiles_are_cleaned_up_but_foreign_files_stay(self):
        (self.root / "claude/profiles/opus.json").write_text("{}")
        (self.root / "codex/astra.config.toml").write_text("")
        self.assertEqual(self.run_sync().returncode, 0)
        (self.bin / "mine").write_text("#!/bin/sh\necho hi\n")
        manual = self.home / ".codex/manual.config.toml"
        manual.write_text("keep")
        (self.root / "claude/profiles/opus.json").unlink()
        (self.root / "codex/astra.config.toml").unlink()
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.bin / "claude-opus").exists())
        self.assertFalse((self.bin / "codex-astra").exists())
        self.assertFalse((self.home / ".codex/astra.config.toml").is_symlink())
        self.assertTrue((self.bin / "mine").exists())
        self.assertEqual(manual.read_text(), "keep")

    def test_settings_merge_keeps_unmanaged_keys_and_drops_removed_ones(self):
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text(json.dumps({"theme": "dark", "hooks": {"old": 1}}))
        self.write_source({"hooks": {"new": 1}, "outputStyle": "x"})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        # hooks.old は設定 repo が置いたものではないので残る。
        self.assertEqual(json.loads(self.settings.read_text()),
                         {"theme": "dark", "hooks": {"old": 1, "new": 1}, "outputStyle": "x"})
        self.write_source({"hooks": {}})
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertEqual(json.loads(self.settings.read_text()), {"theme": "dark", "hooks": {"old": 1}})

    def test_user_added_entries_under_managed_objects_stay(self):
        self.write_source({"enabledPlugins": {"a@m": True}, "env": {"X": "1"}})
        self.assertEqual(self.run_sync().returncode, 0)
        data = json.loads(self.settings.read_text())
        data["enabledPlugins"]["trial@m"] = True
        self.settings.write_text(json.dumps(data))
        self.write_source({"enabledPlugins": {"b@m": True}, "env": {"X": "1"}})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()),
                         {"enabledPlugins": {"trial@m": True, "b@m": True}, "env": {"X": "1"}})

    def test_object_source_replaces_a_scalar_value(self):
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text(json.dumps({"env": "broken"}))
        self.write_source({"env": {"X": "1"}})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()), {"env": {"X": "1"}})

    def test_settings_changed_by_the_app_are_overwritten_with_a_warning(self):
        self.write_source({"outputStyle": "x"})
        self.assertEqual(self.run_sync().returncode, 0)
        data = json.loads(self.settings.read_text())
        data["outputStyle"] = "changed-in-app"
        self.settings.write_text(json.dumps(data))
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("outputStyle", result.stderr)
        self.assertEqual(json.loads(self.settings.read_text())["outputStyle"], "x")

    def test_unchanged_settings_are_not_rewritten(self):
        self.write_source({"outputStyle": "x"})
        self.assertEqual(self.run_sync().returncode, 0)
        before = self.settings.stat().st_mtime_ns
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("反映する", result.stdout)
        self.assertEqual(self.settings.stat().st_mtime_ns, before)

    def test_broken_source_leaves_settings_alone(self):
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text('{"theme": "dark"}')
        (self.root / "claude/settings.json").write_text("{broken")
        result = self.run_sync()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.settings.read_text(), '{"theme": "dark"}')

    def test_hooks_of_nix_and_of_the_checkout_run_side_by_side(self):
        ask = group("/nix/store/x/bin/claudish-hook", matcher="AskUserQuestion")
        gate = group("memory-write-gate.py", matcher="Edit|Write")
        catalog = group("catalog.py")
        self.write_nix({"hooks": {"PreToolUse": [ask]}})
        self.write_source({"hooks": {"PreToolUse": [gate], "Stop": [catalog]}})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()),
                         {"hooks": {"PreToolUse": [ask, gate], "Stop": [catalog]}})

    def test_the_translation_hooks_run_once_while_the_checkout_still_lists_them(self):
        start = group("/nix/store/x/bin/plamo-translate-hook", "/nix/store/x/bin/claudish-hook")
        show = group("/nix/store/x/bin/claudish-hook")
        self.write_source({"hooks": {
            "SessionStart": [group(WRAPPED_PLAMO, "mine.py", WRAPPED_CLAUDISH)],
            "MessageDisplay": [group(WRAPPED_EITHER)],
        }})
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertIn("MessageDisplay", json.loads(self.settings.read_text())["hooks"])
        self.write_nix({"hooks": {"SessionStart": [start], "MessageDisplay": [show]}})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()),
                         {"hooks": {"SessionStart": [start, group("mine.py")], "MessageDisplay": [show]}})

    def test_only_the_wrappers_that_nix_replaces_are_dropped_from_the_checkout(self):
        checkout = {
            "SessionStart": [group(WRAPPED_PLAMO, WRAPPED_CLAUDISH, matcher="startup")],
            "MessageDisplay": [group(WRAPPED_EITHER)],
            "UserPromptSubmit": [group(WRAPPED_PLAMO)],
            "PreToolUse": [group("python3 ~/.claude/hooks/log-plamo-translate-hook.py"),
                           group(WRAPPED_EITHER, matcher="AskUserQuestion")],
            "Stop": [group("python3 ~/.claude/hooks/check-claudish-hook.py")],
        }
        self.write_source({"hooks": checkout})
        notify = {"Notification": [group("notify.sh")]}
        self.write_nix({"hooks": notify})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()), {"hooks": checkout | notify})

        rewrite = group("/nix/store/x/bin/claudish-hook")
        nix = {"SessionStart": [group("/nix/store/x/bin/plamo-translate-hook")],
               "MessageDisplay": [rewrite], "PreToolUse": [rewrite]}
        self.write_nix({"hooks": nix})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()), {"hooks": nix | {
            "UserPromptSubmit": checkout["UserPromptSubmit"],
            "PreToolUse": [rewrite, group("python3 ~/.claude/hooks/log-plamo-translate-hook.py")],
            "Stop": checkout["Stop"],
        }})

    def test_hook_events_that_nix_or_the_checkout_drops_are_removed(self):
        ask, gate, own = group("claudish-hook"), group("gate.py"), group("own.py")
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text(json.dumps({"model": "opus", "hooks": {"Notification": [own]}}))
        self.write_nix({"hooks": {"MessageDisplay": [ask], "PreToolUse": [ask]}})
        self.write_source({"hooks": {"PreToolUse": [gate], "Stop": [gate]}})
        self.assertEqual(self.run_sync().returncode, 0)
        self.write_nix({})
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertEqual(json.loads(self.settings.read_text()),
                         {"model": "opus", "hooks": {"Notification": [own], "PreToolUse": [gate], "Stop": [gate]}})
        self.write_source({})
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertEqual(json.loads(self.settings.read_text()), {"model": "opus", "hooks": {"Notification": [own]}})

    def test_nix_wins_over_the_checkout_only_for_the_same_key(self):
        self.write_nix({"env": {"A": "nix", "B": "nix"}, "outputStyle": "nix"})
        self.write_source({"env": {"A": "repo", "C": "repo"}, "outputStyle": "repo", "language": "ja"})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()),
                         {"env": {"A": "nix", "B": "nix", "C": "repo"}, "outputStyle": "nix", "language": "ja"})

    def test_unreadable_hooks_in_the_checkout_leave_settings_alone(self):
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text('{"theme": "dark"}')
        self.write_nix({"hooks": {"Stop": [group("claudish-hook")]}})
        self.write_source({"hooks": {"Stop": "text"}})
        result = self.run_sync()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.settings.read_text(), '{"theme": "dark"}')

    def test_nix_settings_are_applied_without_a_checkout(self):
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text('{"theme": "dark"}')
        self.remove_checkout()
        hooks = {"MessageDisplay": [group("claudish-hook")]}
        self.write_nix({"hooks": hooks})
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.settings.read_text()), {"theme": "dark", "hooks": hooks})

    def test_dry_run_changes_nothing(self):
        (self.root / "claude/profiles/opus.json").write_text("{}")
        (self.root / "codex/astra.config.toml").write_text("")
        self.write_source({"outputStyle": "x"})
        result = self.run_sync("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("claude-opus", result.stdout)
        self.assertFalse(self.bin.exists())
        self.assertFalse(self.settings.exists())
        self.assertFalse((self.home / ".codex").exists())
        self.assertFalse((self.home / ".local/state").exists())

    def make_skill(self, name):
        skill = self.root / "shared/skills" / name
        skill.mkdir(parents=True)
        (skill / "SKILL.md").write_text(f"---\nname: {name}\n---\n")
        return skill

    def test_personal_skills_are_linked_one_by_one_into_the_claude_directory(self):
        mine = self.make_skill("mine")
        synced = self.make_skill("synced")
        (self.root / "shared/skills/README.md").write_text("not a skill")
        self.make_skill("bad name")
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(self.skills / "mine"), str(mine))
        self.assertEqual(os.readlink(self.skills / "synced"), str(synced))
        self.assertEqual(sorted(p.name for p in self.skills.iterdir()), ["mine", "synced"])
        self.assertIn("飛ばす", result.stderr)
        # 2回目は何も変えない。
        again = self.run_sync()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertNotIn(str(self.skills), again.stdout)

    def test_skills_removed_from_the_checkout_are_unlinked_but_others_stay(self):
        self.make_skill("gone")
        self.assertEqual(self.run_sync().returncode, 0)
        local = self.skills / "made-by-claude"
        local.mkdir()
        (local / "SKILL.md").write_text("local\n")
        catalog = self.skills / "poteto-mode"
        catalog.symlink_to("/nix/store/0000000000000000000000000000000-source/skills/poteto-mode")
        for path in sorted((self.root / "shared/skills/gone").rglob("*"), reverse=True):
            path.unlink()
        (self.root / "shared/skills/gone").rmdir()
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.skills / "gone").is_symlink())
        self.assertEqual((local / "SKILL.md").read_text(), "local\n")
        self.assertTrue(catalog.is_symlink())

    def test_links_into_the_checkout_made_by_hand_are_never_removed(self):
        self.skills.mkdir(parents=True)
        other = self.skills / "mine"
        other.symlink_to(self.root / "shared/skills/different")
        same = self.skills / "same"
        same.symlink_to(self.root / "shared/skills/same")
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(other), str(self.root / "shared/skills/different"))
        self.assertEqual(os.readlink(same), str(self.root / "shared/skills/same"))

    def test_entries_the_user_replaced_are_left_when_the_source_goes(self):
        self.make_skill("a")
        self.make_skill("b")
        self.assertEqual(self.run_sync().returncode, 0)
        (self.skills / "a").unlink()
        (self.skills / "a").symlink_to(self.root / "shared/skills/a-renamed")
        (self.skills / "b").unlink()
        (self.skills / "b").mkdir()
        (self.skills / "b/SKILL.md").write_text("local\n")
        for name in ("a", "b"):
            (self.root / "shared/skills" / name / "SKILL.md").unlink()
            (self.root / "shared/skills" / name).rmdir()
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(self.skills / "a"), str(self.root / "shared/skills/a-renamed"))
        self.assertEqual((self.skills / "b/SKILL.md").read_text(), "local\n")
        # 元が戻っても、利用者が置き換えた項目は奪わない。
        self.make_skill("b")
        again = self.run_sync()
        self.assertEqual((self.skills / "b/SKILL.md").read_text(), "local\n")
        self.assertIn("b", again.stderr)

    def test_dry_run_keeps_links_whose_source_is_gone(self):
        self.make_skill("gone")
        self.assertEqual(self.run_sync().returncode, 0)
        (self.root / "shared/skills/gone/SKILL.md").unlink()
        (self.root / "shared/skills/gone").rmdir()
        result = self.run_sync("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("gone", result.stdout)
        self.assertTrue((self.skills / "gone").is_symlink())
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertFalse((self.skills / "gone").is_symlink())

    def test_a_linked_ancestor_of_the_claude_skill_directory_is_refused(self):
        for link in (".local", ".local/share", ".local/share/agent-skills"):
            with self.subTest(link=link):
                self.setUp()
                self.make_skill("mine")
                elsewhere = self.home / "elsewhere"
                elsewhere.mkdir()
                (self.home / link).parent.mkdir(parents=True, exist_ok=True)
                (self.home / link).symlink_to(elsewhere)
                result = self.run_sync()
                self.assertNotEqual(result.returncode, 0)
                # 置き場もリンクも作らない（.local/state の既存の記録は対象外）。
                made = [p for p in elsewhere.rglob("*") if p.is_symlink() or p.name in ("agent-skills", "claude")]
                self.assertEqual(made, [])

    def gone_link_with_record(self, record_dir):
        """記録に gone があり、その元が消えたリンクが残っている状態を作る。"""
        self.skills.mkdir(parents=True)
        (self.skills / "gone").symlink_to(self.root / "shared/skills/gone")
        record_dir.mkdir(parents=True, exist_ok=True)
        (record_dir / "claude-skill-links").write_text("gone\n")

    def test_a_linked_state_directory_or_record_stops_before_touching_skills(self):
        for link in (".local/state", ".local/state/agent-sync", ".local/state/agent-sync/claude-skill-links"):
            with self.subTest(link=link):
                self.setUp()
                elsewhere = self.home / "elsewhere"
                self.gone_link_with_record(elsewhere)
                target = self.home / link
                target.parent.mkdir(parents=True, exist_ok=True)
                if link.endswith("claude-skill-links"):
                    target.symlink_to(elsewhere / "claude-skill-links")
                else:
                    target.symlink_to(elsewhere)
                self.make_skill("mine")
                result = self.run_sync()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(link, result.stderr)
                self.assertEqual((elsewhere / "claude-skill-links").read_text(), "gone\n")
                self.assertEqual(sorted(p.name for p in elsewhere.iterdir()), ["claude-skill-links"])
                self.assertTrue((self.skills / "gone").is_symlink())
                self.assertFalse((self.skills / "mine").exists())

    def test_record_lines_are_not_expanded_as_globs(self):
        cwd = self.home / "cwd"
        cwd.mkdir(parents=True)
        (cwd / "mine").write_text("")
        self.skills.mkdir(parents=True)
        # 手で張った、先の消えたリンク。記録には無いので消さない。
        (self.skills / "mine").symlink_to(self.root / "shared/skills/mine")
        state = self.home / ".local/state/agent-sync"
        state.mkdir(parents=True)
        (state / "claude-skill-links").write_text("*\n")
        result = self.run_sync(cwd=cwd)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.skills / "mine").is_symlink())

    def test_a_directory_that_appears_at_the_entry_is_not_linked_into(self):
        self.make_skill("mine")
        elsewhere = self.home / "elsewhere"
        elsewhere.mkdir()
        # 確認と ln の間に、同じ名前でディレクトリへのリンクが置かれる競合を、ln の直前に作って再現する。
        # スクリプトは PATH の先頭に coreutils を足すので、PATH ではなく関数で ln を差し替える。
        prelude = (f'ln() {{ [ -e "{self.skills}/mine" ] || command ln -s "{elsewhere}" "{self.skills}/mine"; '
                   'command ln "$@"; }\n')
        result = self.run_sync(prelude=prelude)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(elsewhere.iterdir()), [])
        self.assertEqual(os.readlink(self.skills / "mine"), str(elsewhere))
        record = self.home / ".local/state/agent-sync/claude-skill-links"
        self.assertNotIn("mine", record.read_text().split())

    def test_entries_that_are_already_taken_are_not_replaced(self):
        self.make_skill("taken")
        self.make_skill("poteto-mode")
        self.skills.mkdir(parents=True)
        (self.skills / "taken").mkdir()
        (self.skills / "taken/SKILL.md").write_text("local\n")
        catalog = "/nix/store/0000000000000000000000000000000-source/skills/poteto-mode"
        (self.skills / "poteto-mode").symlink_to(catalog)
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.skills / "taken/SKILL.md").read_text(), "local\n")
        self.assertEqual(os.readlink(self.skills / "poteto-mode"), catalog)
        self.assertIn("taken", result.stderr)
        self.assertIn("poteto-mode", result.stderr)

    def test_old_claude_skills_link_into_the_checkout_is_never_written_through(self):
        self.make_skill("mine")
        old = self.home / ".claude/skills"
        old.parent.mkdir(parents=True)
        old.symlink_to(self.root / "shared/skills")
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sorted(p.name for p in (self.root / "shared/skills").iterdir()), ["mine"])
        self.assertTrue((self.skills / "mine").is_symlink())

    def test_a_linked_claude_skill_directory_is_refused(self):
        self.make_skill("mine")
        self.skills.parent.mkdir(parents=True)
        self.skills.symlink_to(self.root / "shared/skills")
        result = self.run_sync()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(sorted(p.name for p in (self.root / "shared/skills").iterdir()), ["mine"])
        self.assertIn(str(self.skills), result.stderr)

    def test_dry_run_does_not_touch_the_claude_skill_directory(self):
        self.make_skill("mine")
        result = self.run_sync("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("mine", result.stdout)
        self.assertFalse(self.skills.exists())

    def write_hermes_config(self, text):
        config = self.home / ".hermes/config.yaml"
        config.parent.mkdir(parents=True)
        config.write_text(text)
        config.chmod(0o600)
        return config

    def test_hermes_reads_the_skills_of_the_checkout_beside_its_own_settings(self):
        config = self.write_hermes_config(
            "model:\n  default: 日本語\nskills:\n  write_approval: true\n  external_dirs:\n    - ~/mine\n")
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(yaml.safe_load(config.read_text()), {
            "model": {"default": "日本語"},
            "skills": {"write_approval": True, "external_dirs": ["~/mine", f"{self.root}/hermes-skills"]},
        })
        self.assertEqual(config.stat().st_mode & 0o777, 0o600)
        before = config.stat()
        again = self.run_sync()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertNotIn("hermes-skills", again.stdout)
        after = config.stat()
        self.assertEqual((after.st_ino, after.st_mtime_ns), (before.st_ino, before.st_mtime_ns))

    def test_hermes_settings_without_a_skill_directory_get_one(self):
        for text in ("", "skills:\n", "skills:\n  external_dirs:\n", "skills: {external_dirs: []}\n"):
            with self.subTest(text=text):
                self.setUp()
                config = self.write_hermes_config(text)
                result = self.run_sync()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(yaml.safe_load(config.read_text()),
                                 {"skills": {"external_dirs": [f"{self.root}/hermes-skills"]}})

    def test_a_skill_directory_the_user_already_listed_is_not_repeated(self):
        text = "skills:\n  external_dirs: ~/config/hermes-skills  # mine\n"
        config = self.write_hermes_config(text)
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertEqual(config.read_text(), text)

    def test_hermes_finds_the_skills_of_the_checkout_at_its_first_launch(self):
        for cloned in (True, False):
            with self.subTest(cloned=cloned):
                self.setUp()
                if not cloned:
                    self.remove_checkout()
                result = self.run_sync(hermes_enabled=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                config = self.home / ".hermes/config.yaml"
                self.assertEqual(yaml.safe_load(config.read_text()),
                                 {"skills": {"external_dirs": [f"{self.root}/hermes-skills"]}})
                self.assertEqual(config.stat().st_mode & 0o777, 0o600)

    def test_linked_hermes_settings_are_changed_in_the_file_they_link_to(self):
        dotfiles = self.home / "dotfiles"
        dotfiles.mkdir()
        linked = dotfiles / "hermes.yaml"
        linked.write_text("model: qwen\n")
        linked.chmod(0o640)
        config = self.home / ".hermes/config.yaml"
        config.parent.mkdir()
        config.symlink_to(linked)
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(config), str(linked))
        self.assertEqual(yaml.safe_load(linked.read_text()),
                         {"model": "qwen", "skills": {"external_dirs": [f"{self.root}/hermes-skills"]}})
        self.assertEqual(linked.stat().st_mode & 0o777, 0o640)
        # Hermes locks beside the linked file too, so that every home that shares the file waits for the others.
        self.assertEqual(sorted(p.name for p in dotfiles.iterdir()), ["hermes.yaml", "hermes.yaml.lock"])
        self.assertEqual([p.name for p in config.parent.iterdir()], ["config.yaml"])

    def wait_until_contended(self, lock):
        inode = os.fstat(lock.fileno()).st_ino
        deadline = time.monotonic() + 10
        while not re.search(rf"-> FLOCK .*:{inode} ", Path("/proc/locks").read_text()):
            self.assertLess(time.monotonic(), deadline, f"nothing waits for {lock.name}")
            time.sleep(0.01)

    def test_repointing_a_linked_hermes_config_while_waiting_for_its_lock_switches_locks(self):
        old, new = self.home / "old.yaml", self.home / "new.yaml"
        old.write_text("model: old\n")
        new.write_text("model: new\n")
        config = self.home / ".hermes/config.yaml"
        config.parent.mkdir()
        config.symlink_to(old)
        repointed = self.home / "repointed"
        repointed.symlink_to(new)
        with (ThreadPoolExecutor(1) as pool, open(f"{old}.lock", "w") as old_lock,
              open(f"{new}.lock", "w") as new_lock):
            fcntl.flock(old_lock, fcntl.LOCK_EX)
            fcntl.flock(new_lock, fcntl.LOCK_EX)
            sync = pool.submit(self.run_sync)
            self.wait_until_contended(old_lock)
            repointed.replace(config)
            fcntl.flock(old_lock, fcntl.LOCK_UN)
            self.wait_until_contended(new_lock)
            self.assertEqual(new.read_text(), "model: new\n")
            fcntl.flock(new_lock, fcntl.LOCK_UN)
            result = sync.result()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(yaml.safe_load(new.read_text()),
                         {"model": "new", "skills": {"external_dirs": [f"{self.root}/hermes-skills"]}})
        self.assertEqual(old.read_text(), "model: old\n")

    def test_a_linked_hermes_directory_is_refused(self):
        for hermes_enabled in (True, False):
            with self.subTest(hermes_enabled=hermes_enabled):
                self.setUp()
                self.write_source({"outputStyle": "x"})
                elsewhere = self.home / "elsewhere"
                elsewhere.mkdir()
                (elsewhere / "config.yaml").write_text("model: qwen\n")
                (self.home / ".hermes").symlink_to(elsewhere)
                result = self.run_sync(hermes_enabled=hermes_enabled)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(".hermes", result.stderr)
                self.assertEqual([p.name for p in elsewhere.iterdir()], ["config.yaml"])
                self.assertEqual((elsewhere / "config.yaml").read_text(), "model: qwen\n")
                self.assertEqual(json.loads(self.settings.read_text()), {"outputStyle": "x"})

    def test_a_home_without_hermes_gets_no_hermes_settings(self):
        self.assertEqual(self.run_sync().returncode, 0)
        self.assertFalse((self.home / ".hermes").exists())

    def test_broken_hermes_settings_are_left_alone_and_do_not_stop_the_rest(self):
        for text in ("skills: [broken", "skills: text\n", "- list\n"):
            with self.subTest(text=text):
                self.setUp()
                self.write_source({"outputStyle": "x"})
                config = self.write_hermes_config(text)
                result = self.run_sync()
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(config.read_text(), text)
                self.assertEqual(json.loads(self.settings.read_text()), {"outputStyle": "x"})

    def test_dry_run_does_not_touch_the_hermes_settings(self):
        config = self.write_hermes_config("skills: {}\n")
        result = self.run_sync("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("hermes-skills", result.stdout)
        self.assertEqual(config.read_text(), "skills: {}\n")
        self.assertEqual([p.name for p in config.parent.iterdir()], ["config.yaml"])

    def test_missing_checkout_is_not_an_error(self):
        self.remove_checkout()
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("clone-repos", result.stderr)
        self.assertFalse(self.bin.exists())
        # ~/.claude/skills のリンク先は、設定 repo がなくても Claude が書けるように用意する。
        self.assertTrue(self.skills.is_dir())


if __name__ == "__main__":
    unittest.main()
