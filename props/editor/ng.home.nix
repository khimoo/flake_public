{ pkgs, ... }:
let
  _NG_PKG = pkgs.callPackage ./ng { };
in
{
  local.gui_apps.ng = [
    {
      pkg = _NG_PKG;
    }
  ];
}
