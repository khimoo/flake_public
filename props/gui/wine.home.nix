{ pkgs, ... }:
let
  wine = import ./wine-ja.nix { inherit pkgs; };
in
{
  local.gui_apps.wine = [
    {
      pkg = wine.package;
      gpu = "main";
    }
  ];
  home.packages = [
    wine.run
    wine.setup
  ];
}
