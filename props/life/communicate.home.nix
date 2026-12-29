# 利用目的（趣味、生活管理）: 人と連絡を取る（Slack、Discord、メール、ビデオ会議）。
{ pkgs, ... }:
{
  local.gui_apps.communicate = [
    {
      pkg = pkgs.discord;
      gpu = "compositor";
      bin = "Discord";
      desktop = "discord.desktop";
      mime = [ "x-scheme-handler/discord" ];
      wayland = true;
    }
    {
      pkg = pkgs.thunderbird;
      gpu = "compositor";
      desktop = "thunderbird.desktop";
      mime = [
        "x-scheme-handler/mailto"
        "message/rfc822"
      ];
    }
  ];
}
