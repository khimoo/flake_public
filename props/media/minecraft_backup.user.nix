name:
{ lib, host, ... }:
let
  backup_storage = import ../system/backup_storage.nix { inherit lib host; };
in
{
  systemd.tmpfiles.rules = [
    "d ${dirOf (backup_storage.path host.minecraft_repo)} 0755 ${name} users -"
  ];
}
