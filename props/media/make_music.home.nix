# 利用目的（趣味）: 音楽を作る・耳コピする。
{ pkgs, ... }:
{
  local.gui_apps.make_music = [
    {
      pkg = pkgs.transcribe;
      gpu = "main";
    }
    {
      pkg = pkgs.vmpk;
      gpu = "main";
    }
  ];
}
