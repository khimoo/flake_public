"""Keep only paths assigned to sync by the Desks fallback rule."""
import os
from pathlib import Path
import subprocess
import sys

ignore = Path(".gitignore")
if not ignore.is_file() or ignore.is_symlink() or os.path.lexists(".git"):
    sys.exit("Desks と親リポジトリの設定を確認してください")

repo = Path(os.fsdecode(subprocess.check_output(["git", "rev-parse", "--show-toplevel"]).rstrip(b"\n")))
keys = sys.stdin.buffer.read().split(b"\0")
candidates = []
for key in keys:
    if key and not any(os.path.lexists(p / ".git") for p in Path(os.fsdecode(key)).parents if p != Path(".")):
        candidates.append(key + b"\0")

# Tracked paths are absent. A more specific ignore rule keeps a file local.
run = subprocess.run(["git", "check-ignore", "-v", "--stdin", "-z"],
                     input=b"".join(candidates), stdout=subprocess.PIPE)
if run.returncode not in (0, 1):
    sys.exit("Desks の Git 管理対象を確認できません")
fields = run.stdout.split(b"\0")[:-1]
for source, _, pattern, path in zip(*[iter(fields)] * 4, strict=True):
    if pattern == b"*" and ignore.samefile(repo / os.fsdecode(source)):
        sys.stdout.buffer.write(path + b"\0")
