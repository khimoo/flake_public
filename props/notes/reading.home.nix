node: repository:
{
  config,
  inputs,
  pkgs,
  ...
}:
let
  inherit (import ../system/failure_notify.nix { }) on_failure;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  imports = [ inputs.memex-nix.homeModules.reading-desk ];
  home.packages = [
    pkgs.rclone
    (pkgs.callPackage ./dpt-rp1-py { })
  ];
  local.gui_apps.reading = [
    {
      pkg = inputs.memex-nix.packages.${system}.book-map;
      gpu = "main";
    }
  ];
  services.reading-desk.enable = true;
  services.library-sync = {
    autoSync = true;
    inherit node repository;
    passwordFile = "${config.home.homeDirectory}/.config/reading/backup.key";
  };
  systemd.user.services = {
    library-sync.Unit.OnFailure = on_failure;
    library-backup.Unit.OnFailure = on_failure;
  };
}
