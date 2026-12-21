# 目的: xsaved のデータ置き場。ユーザーの data_dir に、データ用ディスクの subvol（事実の data_subvolume）をマウントする。
name: data_subvolume: check_mount:
{
  config,
  pkgs,
  inputs,
  host,
  ...
}:
let
  xsaved_base = import ./xsaved_base.nix { inherit inputs pkgs data_subvolume check_mount; home = config.users.users.${name}.home; };
in
if data_subvolume == null then
  builtins.throw "xsaved_data: user selects xsaved_data but has no data_subvolume fact"
else if !check_mount then
  builtins.throw "xsaved_data: check_mount must be true when mounting data_subvolume"
# 手で subvol を作る前でも起動できるよう nofail にする。書き込み前の mount 確認は xsaved が行う（check_mount）。
else
  {
    fileSystems.${xsaved_base.data_dir} = {
      device = host.data_device;
      fsType = "btrfs";
      options = [
        ("subvol=" + data_subvolume)
        "noatime"
        "compress=zstd"
        "nofail"
      ];
    };
  }
