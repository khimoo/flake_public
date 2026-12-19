# 利用目的: ng で Neovim の GUI 編集を行う。
# $EDITOR と $VISUAL を ng-edit にして、git や Claude Code（Ctrl+G）などが開くエディタも ng のウィンドウにする。
{ pkgs, ... }:
let
  ng = import ./ng.nix { inherit pkgs; };
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "ng-edit";
      runtimeInputs = [ ng.package ];
      text = builtins.readFile ./ng-edit.sh;
    })
  ];
  local.neovim.gui_editing = [
    {
      editor = "ng-edit";
    }
  ];
}
