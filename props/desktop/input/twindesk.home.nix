{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  _twindesk_pkg =
    { }:
    (pkgs.callPackage ./twindesk {
      twindesk = inputs.twindesk.packages.${pkgs.stdenv.hostPlatform.system}.default;
    });
  settings_path = config.home.homeDirectory + "/.config/MacShare/settings.json";
  disable_edge_drag = pkgs.writeText "twindesk-disable-edge-drag.py" ''
    import os, re, sys, tempfile
    path = sys.argv[1]
    try:
        text = open(path).read()
    except OSError:
        sys.exit(0)
    # アプリが書く JSON の整形を保つため、該当キーだけを置換する。
    text, n = re.subn(r'("edgeDrag"\s*:\s*)true', r'\g<1>false', text, count=1)
    if n == 0:
        sys.exit(0)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".settings-")
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)
  '';
in
{
  # 画面端のファイルドラッグ受け皿 (drop edge) は niri では通常ウィンドウとして
  # 現れて邪魔になるため、設定ファイル側で常に無効化する。
  home.activation.twindeskDisableEdgeDrag = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -z "''${DRY_RUN_CMD:-}" ] && [ -e "${settings_path}" ]; then
      run ${lib.getExe' pkgs.python3 "python3"} ${disable_edge_drag} "${settings_path}"
    fi
  '';
  # オーバーレイが起動するセッションでは gui_apps がこの autostart を作らない。
  # 本体の「Open at login」が書く twindesk.desktop とは別名にする。
  local.gui_apps.twindesk = [
    {
      pkg = _twindesk_pkg { };
      bin = "twindesk";
      name = "twindesk-tray";
      autostart = true;
      flags = "--hidden";
    }
  ];
}
