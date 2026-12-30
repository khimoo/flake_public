# 利用目的（趣味）: ピアノを練習する。
{ pkgs, inputs, ... }:
{
  local.gui_apps.practice_piano = [
    {
      pkg = inputs.piano-rhythm.packages.${pkgs.stdenv.hostPlatform.system}.default;
      gpu = "main";
    }
  ];
}
