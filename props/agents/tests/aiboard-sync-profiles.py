"""Tests for sync-profiles.py with a fake hermes executable (no real Hermes, no network)."""
import importlib.util
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('sync_profiles', HERE / 'sync-profiles.py')
sync_profiles = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sync_profiles)

FAKE_HERMES = textwrap.dedent('''\
    #!{python}
    import json, os, shutil, sys
    from pathlib import Path
    root = Path(os.environ['HERMES_HOME'])
    with open(root / 'calls.jsonl', 'a') as log:
        log.write(json.dumps(sys.argv[1:]) + '\\n')
    args = sys.argv[1:]
    if args[:2] == ['profile', 'create']:
        d = root / 'profiles' / args[2]
        d.mkdir(parents=True)
        (d / 'config.yaml').write_text('model:\\n  default: x\\n')
    elif args[2:4] == ['plugins', 'install']:
        d = root / 'profiles' / args[1] / 'plugins'
        d.mkdir(exist_ok=True)
        (d / '.install-metadata.json').write_text(json.dumps({{args[4] + '-dir': {{'catalog': {{'name': args[4]}}}}}}))
    elif args[:2] == ['profile', 'delete']:
        shutil.rmtree(root / 'profiles' / args[2])
    elif args[0] == '-p' and args[2:4] == ['config', 'set']:
        import yaml
        path = root / 'profiles' / args[1] / 'config.yaml'
        value = yaml.safe_load(path.read_text()) or {{}}
        node = value
        keys = args[4].split('.')
        for key in keys[:-1]:
            node = node.setdefault(key, {{}})
        node[keys[-1]] = yaml.safe_load(args[5])
        path.write_text(yaml.safe_dump(value))
    elif args[0] == '-p' and args[2:4] == ['auth', 'remove']:
        path = root / 'profiles' / args[1] / 'auth.json'
        data = json.loads(path.read_text())
        data['credential_pool'][args[4]] = [e for e in data['credential_pool'][args[4]] if e['id'] != args[5]]
        path.write_text(json.dumps(data))
''')

VERTEX = textwrap.dedent('''\
    vertex:
      region: global
      project_id: proj
    providers:
      vertexcloud:
        name: Vertex
        api: https://example.invalid/openapi
        discover_models: false
        key_cmd: "'env' 'CLOUDSDK_CONFIG=/h/.config/gcloud' '/nix/store/old-google-cloud-sdk/bin/gcloud' 'auth' 'print-access-token'"
        extra_headers:
          x-goog-user-project: proj
''')


class SyncProfilesTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.root = self.home / '.hermes'
        (self.root / 'profiles').mkdir(parents=True)
        self.hermes = self.home / 'hermes'
        self.hermes.write_text(FAKE_HERMES.format(python=sys.executable))
        self.hermes.chmod(self.hermes.stat().st_mode | stat.S_IEXEC)
        (self.home / 'gemini-key').write_text('secret-key\n')
        (self.home / 'vertex.yaml').write_text(VERTEX)
        self.manifest = {
            'defaults': {'toolsets': 'file,web', 'reasoning': None},
            'profile_defaults': {
                'config': {'memory.memory_enabled': False, 'skills.external_dirs': ['{home}/.hermes/skills']},
                'env': {'WIKI_PATH': '{home}/wiki'},
            },
            'agents': {
                'opus': {'profile': 'aiboard-opus', 'model': 'opus', 'provider': 'claude-x', 'plugins': ['claude-x']},
                'gem': {'profile': 'aiboard-gem', 'model': 'g', 'provider': 'gemini'},
                'vtx': {'profile': 'aiboard-vtx', 'model': 'v', 'provider': 'custom:vertexcloud'},
                'cx': {'profile': 'aiboard-cx', 'model': 'c', 'provider': 'openai-codex'},
            },
        }

    def tearDown(self):
        self.tmp.cleanup()

    def sync(self):
        agents = self.home / 'agents.json'
        agents.write_text(json.dumps(self.manifest))
        spec = {
            'home': str(self.home), 'hermes': str(self.hermes), 'agents_file': str(agents),
            'gcloud': '/nix/store/new-google-cloud-sdk/bin/gcloud',
            'gemini_key_file': str(self.home / 'gemini-key'), 'vertex_provider_file': str(self.home / 'vertex.yaml'),
        }
        path = self.home / 'spec.json'
        path.write_text(json.dumps(spec))
        return subprocess.run([sys.executable, str(HERE / 'sync-profiles.py'), str(path)],
                              capture_output=True, text=True, check=True, env=os.environ | {'HERMES_HOME': ''})

    def calls(self):
        path = self.root / 'calls.jsonl'
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def config(self, profile):
        import yaml
        return yaml.safe_load((self.root / 'profiles' / profile / 'config.yaml').read_text())

    def test_creates_profiles_and_writes_config(self):
        result = self.sync()
        opus = self.config('aiboard-opus')
        self.assertEqual(opus['model'], {'default': 'opus', 'provider': 'claude-x'})
        self.assertEqual(opus['platform_toolsets']['cli'], ['file', 'web'])
        self.assertIs(opus['memory']['memory_enabled'], False)
        self.assertEqual(opus['skills']['external_dirs'], [f'{self.home}/.hermes/skills'])
        self.assertNotIn('agent', opus)  # reasoning null is left unset
        self.assertNotIn('plugins', opus)
        self.assertIn('aiboard-cx: openai-codex にログインしていません', result.stderr)

    def test_login_of_the_default_profile_is_enough(self):
        (self.root / 'auth.json').write_text(json.dumps({'credential_pool': {'openai-codex': [{'id': 'c1'}]}}))
        self.assertNotIn('ログインしていません', self.sync().stderr)

    def test_vertex_block_uses_current_gcloud(self):
        self.sync()
        vtx = self.config('aiboard-vtx')
        self.assertEqual(vtx['vertex'], {'region': 'global', 'project_id': 'proj'})
        provider = vtx['providers']['vertexcloud']
        self.assertEqual(provider['extra_headers'], {'x-goog-user-project': 'proj'})
        self.assertIs(provider['discover_models'], False)
        self.assertIn('/nix/store/new-google-cloud-sdk/bin/gcloud', provider['key_cmd'])
        self.assertNotIn('old-google-cloud-sdk', provider['key_cmd'])
        self.assertNotIn('providers', self.config('aiboard-gem'))

    def test_env_and_manual_credentials(self):
        directory = self.root / 'profiles' / 'aiboard-gem'
        directory.mkdir()
        (directory / 'config.yaml').write_text('model:\n  default: g\n')
        (directory / '.env').write_text('# comment\nWIKI_PATH=/old\nOTHER=1\n')
        (directory / 'auth.json').write_text(json.dumps({'credential_pool': {'gemini': [
            {'id': 'm1', 'source': 'manual'}, {'id': 'e1', 'source': 'env:GEMINI_API_KEY'}]}}))
        self.sync()
        env = (directory / '.env').read_text()
        self.assertEqual(env, f'# comment\nWIKI_PATH={self.home}/wiki\nOTHER=1\nGEMINI_API_KEY=secret-key\n')
        self.assertEqual(stat.S_IMODE((directory / '.env').stat().st_mode), 0o600)
        pool = json.loads((directory / 'auth.json').read_text())['credential_pool']['gemini']
        self.assertEqual([e['id'] for e in pool], ['e1'])
        self.assertNotIn('GEMINI_API_KEY', (self.root / 'profiles' / 'aiboard-opus' / '.env').read_text())

    def test_installs_only_missing_catalog_plugins(self):
        plugins = self.root / 'profiles' / 'aiboard-opus' / 'plugins'
        plugins.mkdir(parents=True)
        (plugins / '.install-metadata.json').write_text(json.dumps({'claude-x-dir': {'catalog': {'name': 'claude-x'}}}))
        (plugins.parent / 'config.yaml').write_text('model:\n  default: opus\n')
        self.manifest['agents']['opus']['plugins'] = ['claude-x', 'other']
        self.sync()
        installs = [c[:5] for c in self.calls() if 'plugins' in c]
        self.assertEqual(installs, [['-p', 'aiboard-opus', 'plugins', 'install', 'other']])

    def test_deletes_only_unlisted_aiboard_profiles(self):
        for name in ('aiboard-old', 'personal'):
            (self.root / 'profiles' / name).mkdir()
        self.sync()
        self.assertIn(['profile', 'delete', 'aiboard-old', '--yes'], self.calls())
        self.assertTrue((self.root / 'profiles' / 'personal').is_dir())

    def test_second_run_changes_nothing(self):
        self.sync()
        before = len(self.calls())
        self.sync()
        self.assertEqual(len(self.calls()), before)

    def test_rejects_profile_without_prefix(self):
        self.manifest['agents']['bad'] = {'profile': 'personal', 'model': 'm', 'provider': 'gemini'}
        with self.assertRaises(subprocess.CalledProcessError):
            self.sync()


if __name__ == '__main__':
    unittest.main()
