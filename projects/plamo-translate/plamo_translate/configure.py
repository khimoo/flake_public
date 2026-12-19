"""Enable queue-backed PLaMo in a Hermes configuration file."""

import argparse
from collections.abc import MutableMapping
import os
from pathlib import Path
import stat
import tempfile

from ruamel.yaml import YAML
from ruamel.yaml.error import YAMLError

_PLUGIN = "plamo-translate"


def _revision(file: os.stat_result | None) -> tuple[int, ...] | None:
    if file is None:
        return None
    return file.st_dev, file.st_ino, file.st_mtime_ns, file.st_ctime_ns


def configure(path: Path) -> None:
    path = path.resolve()
    yaml = YAML()
    yaml.preserve_quotes = True
    try:
        original = path.stat()
    except FileNotFoundError:
        original = None
        config = {}
    else:
        if not stat.S_ISREG(original.st_mode):
            raise ValueError("configuration must be a regular file")
        with path.open(encoding="utf-8") as source:
            config = yaml.load(source)
    if config is None:
        config = {}
    if not isinstance(config, MutableMapping):
        raise ValueError("configuration must be a mapping")

    plugins = config.get("plugins")
    if plugins is None:
        plugins = config["plugins"] = {}
    if not isinstance(plugins, MutableMapping):
        raise ValueError("plugins must be a mapping")

    for key in ("enabled", "disabled"):
        items = plugins.get(key)
        if items is not None and (
            not isinstance(items, list) or not all(isinstance(item, str) for item in items)
        ):
            raise ValueError(f"plugins.{key} must be a list of strings")

    enabled = plugins.get("enabled")
    disabled = plugins.get("disabled") or []
    timeout = plugins.get("hook_callback_timeout")
    needs_zero = not isinstance(timeout, int) or isinstance(timeout, bool) or timeout != 0
    if not needs_zero and enabled is not None and _PLUGIN in enabled and _PLUGIN not in disabled:
        return

    plugins["hook_callback_timeout"] = 0
    if enabled is None:
        enabled = plugins["enabled"] = []
    if _PLUGIN not in enabled:
        enabled.append(_PLUGIN)
    for index in range(len(disabled) - 1, -1, -1):
        if disabled[index] == _PLUGIN:
            del disabled[index]

    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    output = tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", prefix=f".{path.name}.", dir=path.parent, delete=False
    )
    temp_path = Path(output.name)
    try:
        with output:
            yaml.dump(config, output)
            output.flush()
            if original is not None:
                os.fchmod(output.fileno(), stat.S_IMODE(original.st_mode))
            os.fsync(output.fileno())
        try:
            current = path.stat()
        except FileNotFoundError:
            current = None
        if _revision(current) != _revision(original):
            raise ValueError("configuration changed during activation")
        os.replace(temp_path, path)
    finally:
        temp_path.unlink(missing_ok=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    args = parser.parse_args()
    try:
        configure(args.config)
    except (YAMLError, UnicodeError):
        parser.exit(1, "Could not configure Hermes PLaMo. Invalid YAML configuration.\n")
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Could not configure Hermes PLaMo. {exc}\n")


if __name__ == "__main__":
    main()
