# 利用目的（趣味）: 絵や図を描く。
{ pkgs, inputs, ... }:
{
  local.gui_apps.draw = [
    {
      pkg = pkgs.krita;
    }
    {
      pkg = inputs.rnote.packages.${pkgs.stdenv.hostPlatform.system}.default;
    }
    {
      pkg = pkgs.mypaint;
    }
  ];
}
