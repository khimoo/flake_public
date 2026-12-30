"""Hermes の config.yaml の skills.external_dirs に、スキルの置き場を 1 つ足す。すでにあれば何も変えない。

Hermes 1.0.6 は、この値を利用者の config.yaml からだけ読む（agent/skill_utils.py の get_external_skills_dirs）。
/etc/hermes/config.yaml に置いても読まれず、`hermes config set skills.external_dirs` まで拒まれるようになる。
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

import yaml


def external_dirs(config):
    config = {} if config is None else config
    if not isinstance(config, dict):
        raise ValueError('最上位がマッピングではない')
    skills = config.get('skills')
    skills = {} if skills is None else skills
    # `hermes config set` は、マッピングでない skills を警告なしに置き換える。
    if not isinstance(skills, dict):
        raise ValueError('skills がマッピングではない')
    # Hermes は、文字列 1 つだけの値も置き場 1 つとして読む。
    dirs = skills.get('external_dirs') or []
    dirs = [dirs] if isinstance(dirs, str) else dirs
    if not isinstance(dirs, list):
        raise ValueError('skills.external_dirs がリストではない')
    return dirs


def set_external_dirs(hermes, config, dirs):
    subprocess.run(
        [hermes, '-p', 'default', 'config', 'set', 'skills.external_dirs', json.dumps(dirs, ensure_ascii=False)],
        env=os.environ | {'HERMES_HOME': str(config.parent)},
        check=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('hermes')
    parser.add_argument('config', type=Path)
    parser.add_argument('entry')
    args = parser.parse_args()
    try:
        dirs = external_dirs(
            yaml.safe_load(args.config.read_text(encoding='utf-8-sig')) if args.config.exists() else None)
        if args.entry in [os.path.expanduser(str(path)) for path in dirs]:
            return 0
        print(f'{args.config} の skills.external_dirs に {args.entry} を足す')
        if not args.dry_run:
            set_external_dirs(args.hermes, args.config, [*dirs, args.entry])
    except (OSError, ValueError, yaml.YAMLError, subprocess.CalledProcessError) as e:
        print(f'{args.config} を変えない: {e}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
