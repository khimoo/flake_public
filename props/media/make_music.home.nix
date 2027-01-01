# 利用目的（趣味）: 音楽を作る・耳コピする。
{ pkgs, ... }:
let
  mcp = import ./musa/mcp.nix { inherit pkgs; };
  improvisor = import ./musa/improvisor { inherit pkgs; };
in
{
  home.packages = [
    mcp
    improvisor
  ];
  home.file.".local/share/musa/mcp".source = mcp;

  local.gui_apps.musa = {
    pkg = import ./musa { inherit pkgs; };
    gpu = "main";
  };
}
