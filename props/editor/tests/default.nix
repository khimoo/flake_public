# Dev mode (dotfiles-mode) and ng-remote.
{
  lib,
  pkgs,
  named,
  python,
  ...
}:
{
  dotfiles-mode = python "dotfiles-mode" ./dotfiles-mode.py {
    env.DOTFILES_MODE_SCRIPT = ../dotfiles-mode.py;
  };

  # dotfiles-mode restores the store version of an item, so the wrapper's closure must hold every item.
  dotfiles-mode-closure =
    pkgs.runCommand "dotfiles-mode-closure" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        python3 - ${
          lib.concatMapStringsSep " " (p: "${p}/bin/dotfiles-mode") (named "dotfiles-mode")
        } <<'PY'
        import json, os, re, sys
        for wrapper in sys.argv[1:]:
            match = re.search(r"DOTFILES_MODE_MANIFEST=['\"]?(/nix/store/[^\s'\"]+)", open(wrapper).read())
            assert match, f"manifest path not found in {wrapper}"
            for item in json.load(open(match.group(1)))["items"]:
                assert os.path.exists(item["store"]), f"{wrapper}: {item['store']} is not in the closure"
        PY
        touch "$out"
      '';

  ng-remote = python "ng-remote" ./ng-remote.py {
    tools = [
      pkgs.neovim-unwrapped
      pkgs.gawk
    ];
    args = [
      ../ng-remote.sh
      ../ng-remote.lua
    ];
  };
}
