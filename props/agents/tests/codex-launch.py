"""codex-launch.py の版の選び方と、Codex に渡す引数を検証する。Codex は呼ばない。"""
import importlib.util
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parent.parent / "codex-launch.py"
SPEC = importlib.util.spec_from_file_location("codex_launch", SCRIPT_PATH)
launch = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(launch)


def model(slug, visibility="list"):
    return {"slug": slug, "visibility": visibility}


class Latest(unittest.TestCase):
    def test_picks_the_highest_version_of_the_family(self):
        models = [model("gpt-6-sol"), model("gpt-6.1-sol"), model("gpt-5.6-sol"), model("gpt-6-astra")]
        self.assertEqual(launch.latest(models, "sol"), "gpt-6.1-sol")
        self.assertEqual(launch.latest(models, "astra"), "gpt-6-astra")

    def test_compares_versions_as_numbers(self):
        models = [model("gpt-6.9-sol"), model("gpt-6.10-sol")]
        self.assertEqual(launch.latest(models, "sol"), "gpt-6.10-sol")

    def test_ignores_hidden_models(self):
        models = [model("gpt-6-sol"), model("gpt-7-sol", visibility="hide")]
        self.assertEqual(launch.latest(models, "sol"), "gpt-6-sol")

    def test_ignores_ids_of_other_shapes(self):
        models = [model("gpt-6-sol"), model("gpt-7-sol-mini"), model("codex-sol"), model("gpt-reserve")]
        self.assertEqual(launch.latest(models, "sol"), "gpt-6-sol")

    def test_fails_when_the_family_is_missing(self):
        with self.assertRaises(launch.ModelNotFound):
            launch.latest([model("gpt-6-sol")], "astra")


class BuildCommand(unittest.TestCase):
    def test_sets_profile_model_and_subagent_model_before_user_args(self):
        command = launch.build_command("/bin/codex", "astra", "gpt-6-astra", "gpt-6.1-sol", ["exec", "-"])
        self.assertEqual(command, [
            "/bin/codex", "--profile", "astra",
            "-c", 'model="gpt-6-astra"',
            "-c", 'agents.default_subagent_model="gpt-6.1-sol"',
            "exec", "-",
        ])


class LoadCatalog(unittest.TestCase):
    def test_fails_when_codex_fails(self):
        with self.assertRaises(launch.ModelNotFound):
            launch.load_catalog("false")


if __name__ == "__main__":
    unittest.main()
