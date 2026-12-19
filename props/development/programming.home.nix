# 利用目的（趣味）: プログラムを書く。
{ pkgs, ... }:
{
  local.gui_apps.programming = [
    {
      pkg = pkgs.typst;
    }
  ];
}
