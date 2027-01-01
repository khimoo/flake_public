# 手段: Steam でゲームをする。
{ pkgs, ... }:
let
  gamemode = import ./gamemode.nix { inherit pkgs; };
  proton-ge = import ./proton-ge.nix { inherit pkgs; };
in
{
  # Steam の FHS サンドボックス内から起動オプションで呼ぶツール群。
  # gamescope は programs.gamescope.capSysNice が /run/wrappers/bin に置くため、ここには含めない。
  programs.steam.extraPackages = gamemode.packages;
  programs.steam.extraCompatPackages = [ proton-ge ];
  programs.steam.protontricks.enable = true;
}
