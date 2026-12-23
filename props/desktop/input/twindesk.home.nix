{ pkgs, inputs, ... }:
{
  local.gui_apps.twindesk = [
    {
      pkg = inputs.twindesk.packages.${pkgs.stdenv.hostPlatform.system}.default;
      bin = "twindesk";
      desktop = "twindesk.desktop";
      wayland = true;
    }
  ];
}
