"""Install IPA fonts into the existing prefix selected by Wine or protontricks."""

import argparse
import fcntl
import filecmp
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

WINE = os.environ.get("WINE_JA_LOADER", "wine")
SUBSTITUTES = (
    r"HKEY_LOCAL_MACHINE\Software\Microsoft\Windows NT\CurrentVersion\FontSubstitutes"
)
REPLACEMENTS = r"HKEY_CURRENT_USER\Software\Wine\Fonts\Replacements"
FONTS = {
    "ipag.ttf": ("IPAGothic", ["MS Gothic"]),
    "ipagp.ttf": (
        "IPAPGothic",
        [
            "MS PGothic",
            "MS UI Gothic",
            "Meiryo",
            "Meiryo UI",
            "Yu Gothic",
            "Yu Gothic UI",
        ],
    ),
    "ipam.ttf": ("IPAMincho", ["MS Mincho"]),
    "ipamp.ttf": ("IPAPMincho", ["MS PMincho", "Yu Mincho"]),
}
# Proton rewrites Arial and Courier New SystemLink on startup. Wine skips
# those links for substituted families and falls back through MS UI Gothic.
SUBSTITUTIONS = {
    "Arial": "IPAPGothic",
    "Arial Bold": "IPAPGothic",
    "Courier New": "IPAGothic",
    "Courier New Bold": "IPAGothic",
}
PROTON_CHINESE_FONTS = ("msyh.ttf", "msyhbd.ttf", "simsun.ttc")


def query(key):
    output = subprocess.check_output([WINE, "reg", "query", key])
    return {
        name.decode("ascii", "replace").lower()
        for name in re.findall(rb"^    (.+?)    REG_", output, re.MULTILINE)
    }


def changes():
    substitutes = query(SUBSTITUTES)
    if not substitutes:
        raise SystemExit("Could not read Wine FontSubstitutes")
    for name, family in SUBSTITUTIONS.items():
        if name.lower() not in substitutes:
            yield SUBSTITUTES, name, family
    try:
        replacements = query(REPLACEMENTS)
    except subprocess.CalledProcessError as error:
        # Fresh Wine prefixes can lack the entire Replacements key.
        if error.returncode != 1:
            raise
        replacements = {}
    for family, aliases in FONTS.values():
        for alias in aliases:
            if alias.lower() not in replacements:
                yield REPLACEMENTS, alias, family


def main():
    parser = argparse.ArgumentParser(prog="wine-ja-fonts", description=__doc__)
    parser.add_argument("fonts", type=Path, help=argparse.SUPPRESS)
    parser.add_argument(
        "--auto", action="store_true", help="skip an already configured prefix"
    )
    parser.add_argument(
        "--init", action="store_true", help="initialize a new Wine prefix"
    )
    args = parser.parse_args()
    prefix = Path(os.environ.get("WINEPREFIX", ""))
    if not prefix.is_absolute() or not shutil.which(WINE):
        parser.error("Set an absolute WINEPREFIX and put its wine on PATH")
    if args.init:
        prefix.mkdir(mode=0o700, parents=True, exist_ok=True)
    if not prefix.is_dir():
        parser.error("Wine prefix does not exist")

    # Several Steam launchers can start against the same prefix at once.
    with (prefix / ".wine-ja-fonts.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        target = prefix / "drive_c/windows/Fonts"
        # Wine reads the fonts when it starts, so this precedes every Wine command.
        unlink_chinese_fonts(target)
        marker = target / ".wine-ja-fonts"
        version = f"{__file__} {args.fonts}"
        if (
            args.auto
            and marker.is_file()
            and marker.read_text() == version
            and all((target / name).is_file() for name in FONTS)
        ):
            return
        if args.init and not target.is_dir():
            subprocess.run([WINE, "wineboot", "-i"], check=True)
        if not target.is_dir():
            parser.error("Wine prefix has no Windows Fonts directory")
        install(target, args.fonts)
        with tempfile.NamedTemporaryFile(dir=target, mode="w", delete=False) as stamp:
            stamp.write(version)
        os.replace(stamp.name, marker)
        print(f"Japanese fonts configured in {prefix}")


def unlink_chinese_fonts(target):
    """Proton keeps links to fonts that its current version no longer ships."""
    for name in PROTON_CHINESE_FONTS:
        link = target / name
        if link.is_symlink() and "/files/share/" in os.readlink(link):
            link.unlink()


def install(target, fonts):
    sources = {name: next(fonts.rglob(name)) for name in FONTS}
    for name, source in sources.items():
        dest = target / name
        if dest.is_symlink() or (
            dest.exists() and not filecmp.cmp(source, dest, shallow=False)
        ):
            raise SystemExit(f"Refusing to replace {dest}")

    updates = list(changes())
    for name, source in sources.items():
        dest = target / name
        if not dest.exists():
            with source.open("rb") as src, dest.open("xb") as dst:
                shutil.copyfileobj(src, dst)
    for key, name, value in updates:
        subprocess.run(
            [WINE, "reg", "add", key, "/v", name, "/d", value, "/f"],
            stdout=subprocess.DEVNULL,
            check=True,
        )
    if updates and list(changes()):
        raise SystemExit("Wine did not retain all font settings")


if __name__ == "__main__":
    main()
