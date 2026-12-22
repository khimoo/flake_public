name: backup_dir: minecraft_repo:
{ lib, ... }:
let
  backup_storage = import ../system/backup_storage.nix { inherit lib backup_dir; };
in
{
  systemd.tmpfiles.rules = [
    "d ${dirOf (backup_storage.path minecraft_repo)} 0755 ${name} users -"
  ];
}
