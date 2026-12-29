# packages のうち、.desktop を持つのに approved に無いものがあれば、ビルドを止める。
# 端末で動くアプリ（Terminal=true）は GPU で描かないので数えない。
{ lib, pkgs }:
{ packages, approved }:
pkgs.runCommand "gui-gpu-profile-check"
  {
    unapproved = map toString (lib.subtractLists approved packages);
    __structuredAttrs = true;
  }
  ''
    shopt -s nullglob
    failed=
    for pkg in "''${unapproved[@]}"; do
      for file in "$pkg"/share/applications/*.desktop; do
        if ! grep -qi '^Terminal=true' "$file"; then
          echo "gui_apps_use_gpu: $pkg installs ''${file##*/} without local.gui_apps registration" >&2
          failed=1
        fi
      done
    done
    [ -z "$failed" ]
    touch "$out"
  ''
