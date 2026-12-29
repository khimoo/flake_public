attachmentsRepository: desksRepository:
{ config, lib, pkgs, ... }:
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
    include = map (ext: "**/*.${ext}") [
      "pdf" "png" "jpg" "jpeg" "webp" "gif" "svg" "mp4" "csv"
    ];
    exclude = map (dir: "**/${dir}/**") [
      "target" "node_modules" "dist" "build" "__pycache__" "venv" "result"
    ];
    fileFilter = lib.getExe (pkgs.writeShellApplication {
      name = "desk-files";
      runtimeInputs = [ pkgs.gitMinimal pkgs.python3 ];
      text = "exec python3 -I ${./desk_files.py}";
    });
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
