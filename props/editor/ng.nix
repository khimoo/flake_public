{ pkgs }:
let
  _NG_PKG = pkgs.callPackage ../../packages/ng { };
in
{
  needs = [ "linux" ];
  public =
    { }:
    {
      package = _NG_PKG;
    };
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = _NG_PKG;
        };
      }
    ];
}
