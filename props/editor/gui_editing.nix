# 利用目的: ng で Neovim の GUI 編集を行う。
# $EDITOR と $VISUAL を ng-edit にして、git や Claude Code（Ctrl+G）などが開くエディタも ng のウィンドウにする。
{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          editor = "ng-edit";
        };
      }
    ];
  home =
    { ng }:
    {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "ng-edit";
          runtimeInputs = [ ng.package ];
          text = builtins.readFile ../../modules/home-manager/dev/ng-edit/ng-edit.sh;
        })
      ];
    };
}
