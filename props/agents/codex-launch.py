import json
import os
import re
import subprocess
import sys

# 指定しないと子は親のモデルを引き継ぐので、Astra のセッションの子も Astra になる。
SUBAGENT_FAMILY = "sol"


class ModelNotFound(Exception):
    pass


def load_catalog(codex="codex"):
    # Codex は一覧の更新に失敗してもキャッシュから返す。起動する Codex 本体も同じキャッシュを使うので、
    # ここで選ぶのは「Codex が知っている範囲の最新版」になる。
    result = subprocess.run([codex, "debug", "models"], capture_output=True, text=True)
    if result.returncode != 0:
        raise ModelNotFound(f"codex debug models が失敗した: {result.stderr.strip()}")
    try:
        return json.loads(result.stdout)["models"]
    except (json.JSONDecodeError, KeyError, TypeError) as e:
        raise ModelNotFound(f"codex debug models の出力を読めない: {e}") from e


def latest(models, family):
    # Codex の priority は一覧の並び順で、新旧の順の保証はない。
    pattern = re.compile(rf"gpt-(\d+(?:\.\d+)*)-{re.escape(family)}")
    found = []
    for model in models:
        match = pattern.fullmatch(model.get("slug", ""))
        if match and model.get("visibility") == "list":
            found.append((tuple(int(part) for part in match[1].split(".")), model["slug"]))
    if not found:
        raise ModelNotFound(f"Codex のモデル一覧に gpt-<版>-{family} の形のモデルがない")
    return max(found)[1]


def build_command(codex, family, model, subagent_model, args):
    return [
        codex, "--profile", family,
        "-c", f'model="{model}"',
        "-c", f'agents.default_subagent_model="{subagent_model}"',
        *args,
    ]


def main(argv):
    codex, family, *args = argv
    try:
        models = load_catalog(codex)
        command = build_command(codex, family, latest(models, family), latest(models, SUBAGENT_FAMILY), args)
    except ModelNotFound as e:
        print(f"codex-{family}: {e}。起動しない", file=sys.stderr)
        return 1
    os.execv(codex, command)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
