import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(sys.argv.pop(1)).resolve()

FAKE_T3 = """#!{python}
import json, os, sys
with open(os.environ["FAKE_CALLS"], "a") as calls:
    calls.write(json.dumps({{"cwd": os.getcwd(), "args": sys.argv[1:]}}) + "\\n")
if sys.argv[1:3] == ["project", "add"]:
    sys.stderr.write(os.environ.get("FAKE_ADD_ERROR", ""))
    sys.exit(1 if "FAKE_ADD_ERROR" in os.environ else 0)
print(json.dumps({{"status": "completed"}}))
sys.exit(int(os.environ.get("FAKE_START_EXIT", "0")))
"""


class T3PstackRun(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name).resolve()
        self.home = root / "home"
        (self.home / ".local/share/pstack-t3").mkdir(parents=True)
        self.roles = root / "config/pstack-t3/roles.json"
        self.repo = root / "repo"
        (self.repo / "sub").mkdir(parents=True)
        subprocess.run(["git", "init", "-q", self.repo], check=True)
        self.calls_file = root / "calls"
        fakes = root / "bin"
        fakes.mkdir()
        for name, body in {"t3": FAKE_T3.format(python=sys.executable), "curl": "#!/bin/sh\nexit 0\n"}.items():
            (fakes / name).write_text(body)
            (fakes / name).chmod(0o755)
        self.env = {
            "HOME": str(self.home),
            "PATH": f"{fakes}:{os.environ['PATH']}",
            "XDG_CONFIG_HOME": str(root / "config"),
            "FAKE_CALLS": str(self.calls_file),
        }

    def run_script(self, *args, **env):
        return subprocess.run(["bash", "-euo", "pipefail", SCRIPT, *map(str, args)],
                              env=self.env | env, capture_output=True, text=True)

    def calls(self):
        return [json.loads(line) for line in self.calls_file.read_text().splitlines()] if self.calls_file.exists() else []

    def started(self):
        (call,) = [c for c in self.calls() if c["args"][:2] == ["thread", "start"]]
        project, prompt, *rest = call["args"][2:]
        self.assertEqual((call["cwd"], project), (str(self.repo), "."))
        options = {name: rest[rest.index(name) + 1] for name in ("--title", "--provider", "--model")}
        self.assertLessEqual({"--wait", "--json"}, set(rest))
        return prompt, options

    def write_roles(self, roles):
        self.roles.parent.mkdir(parents=True)
        self.roles.write_text(json.dumps({"version": 1, "roles": roles}))

    def assert_refused(self, *args, **env):
        self.calls_file.unlink(missing_ok=True)
        result = self.run_script(*args, **env)
        self.assertEqual(result.returncode, 64, result.stderr)
        self.assertEqual(self.calls(), [])

    def test_help_starts_nothing(self):
        result = self.run_script("--help")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("t3-pstack-run", result.stdout)
        self.assertEqual(self.calls(), [])

    def test_incomplete_or_unknown_arguments_are_refused(self):
        for args in ([], [self.repo], [self.repo, "task", "extra"], ["--model"], ["--model", "--provider", "x"],
                     ["--unknown", self.repo, "task"]):
            with self.subTest(args=args):
                self.assert_refused(*args)

    def test_a_path_outside_a_git_repository_is_refused(self):
        for path in (self.home, self.home / "missing"):
            with self.subTest(path=path):
                self.assert_refused("--model", "opus", path, "task")

    def test_astra_is_refused_wherever_it_is_named(self):
        self.write_roles({"hardest tasks": [{"providerInstanceId": "codex", "model": "gpt-6.3-astra"}]})
        self.assert_refused("--model", "gpt-6.3-Astra", self.repo, "task")
        self.assert_refused("--provider", "codex-astra", "--model", "m", self.repo, "task")
        self.assert_refused(self.repo, "task", T3_PSTACK_MODEL="gpt-6.3-astra")
        self.assert_refused("--provider", "codex", self.repo, "task")

    def test_the_model_comes_from_the_roles_of_the_provider(self):
        self.write_roles({
            "feature": [{"providerInstanceId": "claudeAgent", "model": "small"}],
            "hardest tasks": [{"providerInstanceId": "claudeAgent", "model": "large"}],
            "review": [{"providerInstanceId": "codex", "model": "sol"}],
        })
        self.assert_starts_on("claudeAgent", "large")
        self.assert_starts_on("codex", "sol", "--provider", "codex")

    def assert_starts_on(self, provider, model, *args, **env):
        self.calls_file.unlink(missing_ok=True)
        result = self.run_script(*args, self.repo, "task", **env)
        self.assertEqual(result.returncode, 0, result.stderr)
        _, options = self.started()
        self.assertEqual((options["--provider"], options["--model"]), (provider, model))

    def test_claude_is_preferred_to_the_provider_of_the_hardest_tasks(self):
        self.write_roles({
            "hardest tasks": [{"providerInstanceId": "codex", "model": "sol"}],
            "feature": ["inherit", {"providerInstanceId": "claudeAgent", "model": "opus"}],
        })
        self.assert_starts_on("claudeAgent", "opus")

    def test_a_host_whose_roles_only_name_pi_starts_on_pi(self):
        self.write_roles({
            "feature": "inherit",
            "review": [{"providerInstanceId": "pi", "model": ""}],
            "hardest tasks": [{"providerInstanceId": "pi", "model": "local/qwen"}],
        })
        self.assert_starts_on("pi", "local/qwen")
        self.assert_starts_on("pi", "local/other", "--provider", "pi", "--model", "local/other")
        self.assert_starts_on("claudeAgent", "opus", "--model", "opus")
        self.assert_refused("--provider", "claudeAgent", self.repo, "task")
        self.assert_refused(self.repo, "task", T3_PSTACK_PROVIDER="claudeAgent")

    def test_without_a_model_in_the_roles_nothing_starts(self):
        self.assert_refused(self.repo, "task")
        self.write_roles({"feature": "inherit", "review": [{"providerInstanceId": "codex"}]})
        self.assert_refused(self.repo, "task")
        self.assert_refused("--provider", "codex", self.repo, "task")
        self.roles.write_text("{broken")
        self.assert_refused(self.repo, "task")

    def test_starts_a_poteto_thread_at_the_root_of_the_repository(self):
        result = self.run_script("--model", "opus", self.repo / "sub", "Fix the bug")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), {"status": "completed"})
        prompt, options = self.started()
        self.assertTrue(prompt.startswith("$poteto-mode Fix the bug\n"), prompt)
        self.assertEqual(options, {"--title": "Fix the bug", "--provider": "claudeAgent", "--model": "opus"})

    def test_the_exit_code_of_t3_reaches_the_caller(self):
        result = self.run_script("--model", "opus", self.repo, "task", FAKE_START_EXIT="2")
        self.assertEqual(result.returncode, 2, result.stderr)

    def test_only_an_already_registered_project_may_fail_to_register(self):
        result = self.run_script("--model", "opus", self.repo, "task", FAKE_ADD_ERROR="ProjectAlreadyExistsError: x")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.started()
        self.calls_file.unlink()
        result = self.run_script("--model", "opus", self.repo, "task", FAKE_ADD_ERROR="database is locked")
        self.assertEqual(result.returncode, 1)
        self.assertIn("database is locked", result.stderr)
        self.assertEqual([c["args"][0] for c in self.calls()], ["project"])


if __name__ == "__main__":
    unittest.main()
