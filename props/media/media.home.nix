# 利用目的（趣味）: 動画、音楽、写真を見る・聞く。
{ pkgs, ... }:
{
  local.gui_apps.media = [
    {
      pkg = pkgs.vlc;
    }
    {
      pkg = pkgs.digikam;
    }
    {
      pkg = pkgs.spotify;
      bin = "spotify";
      desktop = "spotify.desktop";
      mime = [ "x-scheme-handler/spotify" ];
      wayland = true;
    }
    {
      pkg = pkgs.yt-dlp;
    }
  ];
}
