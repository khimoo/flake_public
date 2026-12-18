# 手段: Hermes Desktop（Hermes Agent のデスクトップアプリ）を使う。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.hermes-desktop;
          bin = "hermes-desktop";
          desktop = "hermes-desktop.desktop";
          mime = [ "x-scheme-handler/hermes" ];
          wayland = true;
        };
      }
    ];
}
