{ pkgs }:
let
  wine = import ./wine.nix { inherit pkgs; };
in
pkgs.writeShellApplication {
  name = "musa-mcp";
  text = ''
    export WINEPREFIX="''${XDG_DATA_HOME:-$HOME/.local/share}/musa/prefix"
    export WINEDEBUG=-all
    if [[ ! -f "$WINEPREFIX/drive_c/Musa/musa-desktop/resources/runtime-bundle/musa.exe" ]]; then
      echo "Install MUSA Studio with musa --install first." >&2
      exit 1
    fi
    exec ${pkgs.python3}/bin/python3 ${./mcp.py} ${wine}/bin/wine \
      'C:\Musa\musa-desktop\resources\runtime-bundle\musa.exe' mcp "$@"
  '';
}
