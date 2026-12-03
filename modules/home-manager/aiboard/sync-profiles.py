"""Make the aiboard-* Hermes profiles match agents.json.

Owned here: which aiboard-* profiles exist, the config keys listed in agents.json, the Vertex provider block,
plugin links into the Nix store, and the API-key lines of each profile's .env. Everything else in a profile
(sessions, state.db, OAuth logins, keys Hermes writes itself) is left alone.
"""
import fcntl
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys

import yaml

PREFIX = 'aiboard-'


def warn(message):
    print(f'aiboard: {message}', file=sys.stderr)


class Sync:
    def __init__(self, spec):
        self.home = Path(spec['home'])
        self.root = self.home / '.hermes'
        self.hermes = spec['hermes']
        self.gcloud = spec['gcloud']
        self.plugins = spec.get('plugins', {})
        self.gemini_key_file = Path(spec['gemini_key_file'])
        self.vertex_file = Path(spec['vertex_provider_file'])
        self.manifest = json.loads(Path(spec['agents_file']).read_text(encoding='utf-8'))
        self.env = os.environ | {'HOME': str(self.home), 'HERMES_HOME': str(self.root)}
        self.env.pop('AIBOARD_AGENT', None)

    def run(self, *args):
        subprocess.run([self.hermes, *args], env=self.env, check=True,
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)

    def agents(self):
        return {a['profile']: a for a in self.manifest['agents'].values() if a.get('kind', 'hermes') == 'hermes'}

    # --- whole profiles -------------------------------------------------------------------------------
    def sync(self):
        wanted = self.agents()
        for name in wanted:
            if not name.startswith(PREFIX):
                raise SystemExit(f'aiboard: profile {name!r} must start with {PREFIX!r}')
        profiles = self.root / 'profiles'
        if profiles.is_dir():
            for path in sorted(profiles.iterdir()):
                if path.is_dir() and path.name.startswith(PREFIX) and path.name not in wanted:
                    self.run('profile', 'delete', path.name, '--yes')
        for name, agent in wanted.items():
            directory = profiles / name
            if not (directory / 'config.yaml').exists():
                self.run('profile', 'create', name, '--no-alias')
            self.profile(name, directory, agent)

    def profile(self, name, directory, agent):
        self.plugin_links(directory, agent.get('plugins', []))
        self.config(name, directory, self.desired_config(agent))
        self.dotenv(directory, self.desired_env(agent))
        if agent['provider'] == 'gemini':
            self.drop_manual_credentials(name, directory, 'gemini')
        if agent['provider'] == 'openai-codex' and not self.pool(directory).get('openai-codex'):
            warn(f'{name}: openai-codex にログインしていません（hermes -p {name} auth add openai-codex）')

    # --- config.yaml ------------------------------------------------------------------------------------
    def desired_config(self, agent):
        defaults = self.manifest['defaults']
        toolsets = agent.get('toolsets', defaults.get('toolsets'))
        if isinstance(toolsets, str):
            toolsets = toolsets.split(',')
        desired = {
            'model.default': agent['model'],
            'model.provider': agent['provider'],
            'platform_toolsets.cli': toolsets,
            'agent.reasoning_effort': agent.get('reasoning', defaults.get('reasoning')),
        }
        # plugins.enabled is not set: Hermes loads model-provider plugins without it, and writing the list
        # would change which bundled plugins load.
        for key, value in self.manifest.get('profile_defaults', {}).get('config', {}).items():
            desired[key] = self.expand(value)
        if agent['provider'] == 'custom:vertexcloud':
            desired |= self.vertex_config()
        return desired

    def expand(self, value):
        if isinstance(value, str):
            return value.replace('{home}', str(self.home))
        if isinstance(value, list):
            return [self.expand(x) for x in value]
        return value

    def vertex_config(self):
        try:
            value = yaml.safe_load(self.vertex_file.read_text(encoding='utf-8'))
        except OSError:
            warn(f'{self.vertex_file} がないため、Vertex のプロバイダー設定を書けませんでした')
            return {}
        provider = value['providers']['vertexcloud']
        result = flatten(value.get('vertex', {}), 'vertex') | flatten(provider, 'providers.vertexcloud')
        # The secret holds the gcloud store path of the day it was written; point at the current one.
        command = [self.gcloud if part.endswith('/bin/gcloud') else part for part in shlex.split(provider['key_cmd'])]
        result['providers.vertexcloud.key_cmd'] = shlex.join(command)
        return result

    def config(self, name, directory, desired):
        current = yaml.safe_load((directory / 'config.yaml').read_text(encoding='utf-8')) or {}
        for key, value in desired.items():
            if value is not None and lookup(current, key) != value:
                text = json.dumps(value) if isinstance(value, (list, bool)) else str(value)
                self.run('-p', name, 'config', 'set', key, text)

    # --- plugins ------------------------------------------------------------------------------------------
    def plugin_links(self, directory, names):
        plugins = directory / 'plugins'
        for name in names:
            if name not in self.plugins:
                raise SystemExit(f'aiboard: plugin {name!r} is not provided by the Nix module')
            target, link = self.plugins[name], plugins / name
            if link.is_symlink() and os.readlink(link) == target:
                continue
            plugins.mkdir(parents=True, exist_ok=True)
            if link.is_symlink() or link.is_file():
                link.unlink()
            elif link.is_dir():
                shutil.rmtree(link)  # a copy installed by hand with `hermes plugins install`
                self.forget_install(plugins, name)
            link.symlink_to(target)
        if plugins.is_dir():
            for link in plugins.iterdir():
                if link.is_symlink() and os.readlink(link).startswith('/nix/store/') and link.name not in names:
                    link.unlink()

    @staticmethod
    def forget_install(plugins, name):
        path = plugins / '.install-metadata.json'
        try:
            data = json.loads(path.read_text(encoding='utf-8'))
        except (OSError, ValueError):
            return
        if data.pop(name, None) is not None:
            write_private(path, json.dumps(data, indent=2) + '\n')

    # --- .env and credentials ---------------------------------------------------------------------------
    def desired_env(self, agent):
        env = {key: self.expand(value) for key, value in self.manifest.get('profile_defaults', {}).get('env', {}).items()}
        if agent['provider'] == 'gemini':
            try:
                env['GEMINI_API_KEY'] = self.gemini_key_file.read_text(encoding='utf-8').strip()
            except OSError:
                warn(f'{self.gemini_key_file} がないため、GEMINI_API_KEY を書けませんでした')
        return env

    @staticmethod
    def dotenv(directory, desired):
        path = directory / '.env'
        with open(directory / '.env.lock', 'a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            old = path.read_text(encoding='utf-8') if path.exists() else ''
            kept, seen = [], set()
            for line in old.splitlines():
                key = line.split('=', 1)[0].strip() if '=' in line and not line.lstrip().startswith('#') else None
                if key in desired:
                    if key not in seen:
                        kept.append(f'{key}={desired[key]}')
                        seen.add(key)
                    continue
                kept.append(line)
            kept += [f'{key}={value}' for key, value in desired.items() if key not in seen]
            text = '\n'.join(kept) + '\n'
            if text != old:
                write_private(path, text)

    @staticmethod
    def pool(directory):
        try:
            return json.loads((directory / 'auth.json').read_text(encoding='utf-8')).get('credential_pool', {})
        except (OSError, ValueError):
            return {}

    def drop_manual_credentials(self, name, directory, provider):
        # A key registered by hand ranks before the one from .env, so it would keep being used.
        for entry in self.pool(directory).get(provider, []):
            if entry.get('source') == 'manual':
                self.run('-p', name, 'auth', 'remove', provider, entry['id'])


def flatten(block, prefix):
    result = {}
    for key, value in block.items():
        path = f'{prefix}.{key}'
        result |= flatten(value, path) if isinstance(value, dict) else {path: value}
    return result


def lookup(value, key):
    for segment in key.split('.'):
        value = value.get(segment) if isinstance(value, dict) else None
    return value


def write_private(path, text):
    temporary = path.with_name(path.name + '.aiboard-tmp')
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as handle:
        handle.write(text)
    os.replace(temporary, path)


if __name__ == '__main__':
    Sync(json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))).sync()
