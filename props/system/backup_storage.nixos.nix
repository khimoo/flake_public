# バックアップとアーカイブの置き場所として、データ用ディスクの @backup をマウントする。
backup_dir: data_device: { lib, ... }:
let
  backup_storage = import ./backup_storage.nix { inherit lib backup_dir; };
in
{
  # nofail を付けない理由は docs/architecture/disk-tiering.md にある。
  fileSystems.${backup_storage.root} = {
    device = data_device;
    fsType = "btrfs";
    options = [
      "subvol=${backup_storage.subvolume}"
      "noatime"
      "compress=zstd"
    ];
  };
}
