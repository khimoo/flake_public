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
  system = pkgs.stdenv.hostPlatform.system;
  root = "${config.home.homeDirectory}/Reading";
in
{
  imports = [
    inputs.library-sync.homeModules.default
    inputs.quaderno-sync.homeModules.default
  ];
  home.sessionVariables.BOOK_MAP_ROOT = lib.mkDefault root;
  home.packages = [
    pkgs.rclone
    (pkgs.callPackage ./dpt-rp1-py { })
  ];
  local.gui_apps.reading = [
    {
      pkg = inputs.book-map.packages.${system}.default;
      gpu = "main";
    }
  ];
  services.library-sync = {
    enable = true;
    autoSync = true;
    inherit node repository;
    directory = lib.mkDefault "${root}/Library";
    passwordFile = "${config.home.homeDirectory}/.config/reading/backup.key";
    inkMerger = lib.getExe inputs.quaderno-sync.packages.${system}.merge-ink;
  };
  services.quaderno-sync = {
    enable = true;
    directory = lib.mkDefault "${root}/QUADERNO";
  };
  systemd.user.services = {
    library-sync.Unit.OnFailure = on_failure;
    library-backup.Unit.OnFailure = on_failure;
  };
}
