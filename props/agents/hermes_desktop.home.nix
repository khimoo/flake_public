# 手段: Hermes Desktop（Hermes Agent のデスクトップアプリ）を使う。
{ pkgs, ... }:
{
  local.gui_apps.hermes_desktop = [
    {
      pkg = pkgs.hermes-desktop;
      bin = "hermes-desktop";
      desktop = "hermes-desktop.desktop";
      mime = [ "x-scheme-handler/hermes" ];
      wayland = true;
    }
  ];
}
