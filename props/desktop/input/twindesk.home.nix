{ pkgs, inputs, ... }:
let
  _twindesk_pkg =
    { }:
    (pkgs.callPackage ./twindesk {
      twindesk = inputs.twindesk.packages.${pkgs.stdenv.hostPlatform.system}.default;
    });
in
{
  local.gui_apps.twindesk = [
    {
      pkg = _twindesk_pkg { };
      bin = "twindesk";
      desktop = "twindesk.desktop";
      wayland = true;
    }
  ];
}
