{ pkgs }:
let
  _NG_PKG = pkgs.callPackage ./ng { };
in
{
  package = _NG_PKG;
}
