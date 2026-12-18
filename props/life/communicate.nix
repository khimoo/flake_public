# 利用目的（趣味、生活管理）: 人と連絡を取る（Slack、Discord、メール、ビデオ会議）。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.discord;
          name = "discord";
          bin = "Discord";
          desktop = "discord.desktop";
          mime = [ "x-scheme-handler/discord" ];
          wayland = true;
          autostart = true;
          flags = "--start-minimized";
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.thunderbird;
          name = "thunderbird";
          bin = "thunderbird";
          desktop = "thunderbird.desktop";
          mime = [
            "x-scheme-handler/mailto"
            "message/rfc822"
          ];
          autostart = true;
        };
      }
    ];
}
