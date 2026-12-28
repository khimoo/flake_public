node: repository:
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (import ../system/failure_notify.nix { }) on_failure;
in
{
  imports = [ inputs.reading.homeModules.default ];
  systemd.user.services = {
    reading.Unit.OnFailure = on_failure;
    reading-backup = lib.mkIf config.programs.reading.backup.enable {
      Unit.OnFailure = on_failure;
    };
  };
  home.packages = [
    inputs.book-map.packages.${pkgs.stdenv.hostPlatform.system}.default
    (pkgs.callPackage ./dpt-rp1-py { })
  ];
  programs.reading = {
    enable = true;
    quaderno = true;
    inherit node;
    backup = {
      inherit repository;
      passwordFile = "${config.home.homeDirectory}/.config/reading/backup.key";
    };
  };
}
