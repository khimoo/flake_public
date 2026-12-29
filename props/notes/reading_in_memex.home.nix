repository:
{ config, lib, ... }:
let
  inherit (import ../system/failure_notify.nix { }) on_failure;
  memex = config.services.memex;
  guard = {
    Unit.ConditionPathIsDirectory = "${memex.vaultDir}/.git";
    Service.ExecStartPre = "${lib.getExe memex.package} apply-excludes";
  };
in
{
  home.sessionVariables.BOOK_MAP_ROOT = memex.vaultDir;
  services.library-sync.directory = "${memex.vaultDir}/Library";
  services.library-sync.collections.assets = {
    directory = "${memex.vaultDir}/Assets";
    inherit repository;
  };
  services.quaderno-sync.directory = "${memex.vaultDir}/QUADERNO";
  services.memex.excludePaths = [
    "Assets"
    ".Assets-sync"
    "Library"
    ".Library-sync"
    "QUADERNO"
    "Reading"
    ".Reading-share"
  ];
  systemd.user.services = {
    assets-sync = lib.recursiveUpdate guard { Unit.OnFailure = on_failure; };
    assets-backup = lib.recursiveUpdate guard { Unit.OnFailure = on_failure; };
    library-sync = guard;
    library-backup = guard;
  };
}
