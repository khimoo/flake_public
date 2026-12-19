{ pkgs, inputs, ... }:
let
  _twindesk_pkg =
    { }:
    (pkgs.callPackage ./twindesk {
      twindesk = inputs.twindesk.packages.${pkgs.stdenv.hostPlatform.system}.default;
    });
in
{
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
