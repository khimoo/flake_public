{ config, lib, ... }:
let
  memex = config.services.memex;
  guard = {
    Unit.ConditionPathIsDirectory = "${memex.vaultDir}/.git";
    Service.ExecStartPre = "${lib.getExe memex.package} apply-excludes";
  };
in
{
  home.sessionVariables.BOOK_MAP_ROOT = memex.vaultDir;
  services.library-sync.directory = "${memex.vaultDir}/Library";
  services.quaderno-sync.directory = "${memex.vaultDir}/QUADERNO";
  services.memex.excludePaths = [
    "Library"
    ".Library-sync"
    "QUADERNO"
    "Reading"
    ".Reading-share"
  ];
  systemd.user.services = {
    library-sync = guard;
    library-backup = guard;
  };
}
