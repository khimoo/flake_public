# 利用目的（趣味）: 動画、音楽、写真を見る・聞く。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.vlc;
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.digikam;
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.spotify;
          bin = "spotify";
          desktop = "spotify.desktop";
          mime = [ "x-scheme-handler/spotify" ];
          wayland = true;
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.yt-dlp;
        };
      }
    ];
}
