# 利用目的（趣味）: 音楽を作る・耳コピする。
{ pkgs, ... }:
{
  local.gui_apps.make_music = [
    {
      pkg = import ./musa { inherit pkgs; };
      gpu = "main";
    }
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
