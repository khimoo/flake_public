{ pkgs, ... }:
let
  bridge = import ./wine-sni-bridge { inherit pkgs; };
  wine = import ./wine-ja.nix { inherit pkgs; };
in
{
  local.gui_apps.wine = [
    {
      pkg = wine.package;
      gpu = "main";
    }
  ];
  systemd.user.services.wine-sni-bridge = {
    Unit = {
      Description = "Bridge XEmbed tray icons to Quickshell";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    Service = {
      ExecStart = "${bridge}/bin/wine-sni-bridge";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
  home.packages = [
    wine.run
    wine.setup
  ];
}
