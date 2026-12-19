# 利用目的（趣味、生活管理）: 人と連絡を取る（Slack、Discord、メール、ビデオ会議）。
{ pkgs, ... }:
{
  local.gui_apps.communicate = [
    {
      pkg = pkgs.discord;
      name = "discord";
      bin = "Discord";
      desktop = "discord.desktop";
      mime = [ "x-scheme-handler/discord" ];
      wayland = true;
      autostart = true;
      flags = "--start-minimized";
    }
    {
      pkg = pkgs.thunderbird;
      name = "thunderbird";
      bin = "thunderbird";
      desktop = "thunderbird.desktop";
      mime = [
        "x-scheme-handler/mailto"
        "message/rfc822"
      ];
      autostart = true;
    }
  ];
}
