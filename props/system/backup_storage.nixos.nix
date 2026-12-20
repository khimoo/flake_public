# バックアップとアーカイブの置き場所として、データ用ディスクの @backup をマウントする。
{ lib, host, ... }:
let
  backup_storage = import ./backup_storage.nix { inherit lib host; };
in
{
  # nofail を付けない理由は docs/architecture/disk-tiering.md にある。
  fileSystems.${backup_storage.root} = {
    device = host.data_device;
    fsType = "btrfs";
    options = [
      "subvol=${backup_storage.subvolume}"
      "noatime"
      "compress=zstd"
    ];
  };
}
