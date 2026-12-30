{ pkgs, ... }:
let
  _NG_PKG = pkgs.callPackage ./ng { };
in
{
  local.neovim.ng = [ { specs = [ ./ng.lua ]; } ];
  local.gui_apps.ng = [
    {
      pkg = _NG_PKG;
      gpu = "main";
    }
  ];
}
