# 手段: Zoom でビデオ会議をする。
{ pkgs, ... }:
{
  local.gui_apps.zoom = [
    {
      pkg = pkgs.zoom-us;
      gpu = "main";
      desktop = "Zoom.desktop";
      mime = [
        "x-scheme-handler/zoommtg"
        "x-scheme-handler/zoomus"
      ];
    }
  ];
}
