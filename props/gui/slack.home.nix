# 手段: Slack で連絡する。
{ pkgs, ... }:
{
  local.gui_apps.slack = [
    {
      pkg = pkgs.slack;
      gpu = "compositor";
      bin = "slack";
      desktop = "slack.desktop";
      mime = [ "x-scheme-handler/slack" ];
      wayland = true;
    }
  ];
}
