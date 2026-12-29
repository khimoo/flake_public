"""Hermes の config.yaml の skills.external_dirs に、スキルの置き場を 1 つ足す。すでにあれば何も変えない。

    hermes-external-skills.py [--dry-run] <config.yaml> <置き場の絶対パス>

Hermes 1.0.6 は、この値を利用者の config.yaml からだけ読む（agent/skill_utils.py の get_external_skills_dirs）。
/etc/hermes/config.yaml に置いても読まれず、`hermes config set skills.external_dirs` まで拒まれるようになる。
"""
import argparse
import fcntl
import os
from pathlib import Path
import shutil
import sys
import tempfile

import yaml


def with_entry(config, entry):
    """entry を足した設定を返す。すでにあれば None を返す。"""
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
        return None
    return config | {'skills': skills | {'external_dirs': [*dirs, entry]}}


def replace(path, config):
    fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=f'{path.name}.')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as handle:
            yaml.safe_dump(config, handle, allow_unicode=True, sort_keys=False)
        if path.exists():
            shutil.copymode(path, temporary)
        os.replace(temporary, path)
    except BaseException:
        os.unlink(temporary)
        raise


def update(path, entry, dry_run):
    config = with_entry(yaml.safe_load(path.read_text(encoding='utf-8-sig')) if path.exists() else None, entry)
    if config is None:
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
        args.config.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        # Hermes が config.yaml を書き換えるときと同じロック（hermes_cli/config_backend.py の path_write_lock）。
        with open(args.config.with_name(f'{args.config.name}.lock'), 'a', encoding='utf-8') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            update(args.config, args.entry, dry_run=False)
    except (OSError, ValueError, yaml.YAMLError) as e:
        print(f'{args.config} を変えない: {e}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
