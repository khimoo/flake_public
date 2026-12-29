# 利用目的（趣味）: 動画、音楽、写真を見る・聞く。
{ pkgs, ... }:
{
  local.gui_apps.media = [
    {
      pkg = pkgs.vlc;
      gpu = "main";
    }
    {
      pkg = pkgs.digikam;
      gpu = "main";
    }
    {
      pkg = pkgs.spotify;
      gpu = "compositor";
      bin = "spotify";
      desktop = "spotify.desktop";
      mime = [ "x-scheme-handler/spotify" ];
      wayland = true;
    }
  ];
}
