"""Hermes の config.yaml の skills.external_dirs に、スキルの置き場を 1 つ足す。すでにあれば何も変えない。

Hermes 1.0.6 は、この値を利用者の config.yaml からだけ読む（agent/skill_utils.py の get_external_skills_dirs）。
/etc/hermes/config.yaml に置いても読まれず、`hermes config set skills.external_dirs` まで拒まれるようになる。
"""
import argparse
import fcntl
import os
from pathlib import Path
import stat
import sys
import tempfile

import yaml


def with_entry(config, entry):
    config = {} if config is None else config
    if not isinstance(config, dict):
        raise ValueError('最上位がマッピングではない')
    skills = config.get('skills')
    skills = {} if skills is None else skills
    if not isinstance(skills, dict):
        raise ValueError('skills がマッピングではない')
    # Hermes は、文字列 1 つだけの値も置き場 1 つとして読む。
    dirs = skills.get('external_dirs') or []
    dirs = [dirs] if isinstance(dirs, str) else dirs
    if not isinstance(dirs, list):
        raise ValueError('skills.external_dirs がリストではない')
    if entry in [os.path.expanduser(str(path)) for path in dirs]:
        return config, False
    return config | {'skills': skills | {'external_dirs': [*dirs, entry]}}, True


def linked_file(path):
    return Path(os.path.realpath(path)) if path.is_symlink() else path


def lock_path(path):
    """Hermes が config.yaml を書き換えるときと同じロック（hermes_cli/auth_store_paths.py の store_lock_path）。"""
    beside_path = path.with_name(f'{path.name}.lock')
    real_path = linked_file(path)
    beside_file = real_path.with_name(f'{real_path.name}.lock')
    if beside_file.exists() or os.access(beside_file.parent, os.W_OK):
        return beside_file
    return beside_path


def open_lock(path):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        return open(path, 'a', encoding='utf-8')
    except PermissionError:
        if not path.exists():
            raise
        return open(path, encoding='utf-8')


def replace(path, config):
    real_path = linked_file(path)
    real_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    mode = stat.S_IMODE(real_path.stat().st_mode) if real_path.exists() else 0o600
    fd, temporary = tempfile.mkstemp(dir=real_path.parent, prefix=f'{real_path.name}.')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as handle:
            os.chmod(fd, mode)
            yaml.safe_dump(config, handle, allow_unicode=True, sort_keys=False)
        os.replace(temporary, real_path)
    except BaseException:
        os.unlink(temporary)
        raise


def update(path, entry, dry_run):
    current = yaml.safe_load(path.read_text(encoding='utf-8-sig')) if path.exists() else None
    config, added = with_entry(current, entry)
    if not added:
        return
    print(f'{path} の skills.external_dirs に {entry} を足す')
    if not dry_run:
        replace(path, config)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('config', type=Path)
    parser.add_argument('entry')
    args = parser.parse_args()
    try:
        if args.dry_run:
            update(args.config, args.entry, dry_run=True)
            return 0
        with open_lock(lock_path(args.config)) as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            update(args.config, args.entry, dry_run=False)
    except (OSError, ValueError, yaml.YAMLError) as e:
        print(f'{args.config} を変えない: {e}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
