attachmentsRepository: desksRepository:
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
  services.library-sync.collections.attachments = {
    directory = "${memex.vaultDir}/attachments";
    repository = attachmentsRepository;
  };
  services.library-sync.collections.desks = {
    directory = "${memex.vaultDir}/Desks";
    repository = desksRepository;
    gitExtensions = [
      ".pdf" ".png" ".jpg" ".jpeg" ".webp" ".gif" ".svg" ".mp4" ".csv"
    ];
  };
  services.quaderno-sync.directory = "${memex.vaultDir}/QUADERNO";
  services.memex.excludePaths = [
    "attachments"
    ".attachments-sync"
    ".Desks-sync"
    "Library"
    ".Library-sync"
    "QUADERNO"
    "Reading"
    ".Reading-share"
  ];
  systemd.user.services = {
    attachments-sync = lib.recursiveUpdate guard { Unit.OnFailure = on_failure; };
    attachments-backup = lib.recursiveUpdate guard { Unit.OnFailure = on_failure; };
    desks-sync = lib.recursiveUpdate guard { Unit.OnFailure = on_failure; };
    desks-backup = lib.recursiveUpdate guard { Unit.OnFailure = on_failure; };
    library-sync = guard;
    library-backup = guard;
  };
}
