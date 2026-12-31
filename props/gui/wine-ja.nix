{ pkgs }:
let
  wine = pkgs.wineWow64Packages.stable;
  setup = pkgs.writeShellScriptBin "wine-ja-fonts" ''
    export WINE_JA_SETUP=1
    exec ${pkgs.python3}/bin/python3 ${./wine-ja-fonts.py} ${pkgs.ipafont}/share/fonts "$@"
  '';
  run = pkgs.writeShellScriptBin "wine-ja-run" ''
    set -eu
    loader=''${1:?usage: wine-ja-run /path/to/wine program [args...]}
    shift
    if [[ $# -gt 0 && $1 != --help && $1 != --version && -z ''${WINE_JA_SETUP:-} ]]; then
      export WINEPREFIX=''${WINEPREFIX:-$HOME/.wine}
      WINE_JA_LOADER="$loader" ${setup}/bin/wine-ja-fonts --auto --init >&2 ||
        echo "wine-ja-fonts: setup failed, continuing with existing fonts" >&2
    fi
    exec "$loader" "$@"
  '';
in
{
  inherit setup run;
  package = pkgs.symlinkJoin {
    name = "wine-ja-${wine.version}";
    paths = [ wine ];
    postBuild = ''
      rm "$out/bin/wine"
      ln -s ${pkgs.writeShellScript "wine" ''
        exec ${run}/bin/wine-ja-run ${wine}/bin/wine "$@"
      ''} "$out/bin/wine"
    '';
  };
}
