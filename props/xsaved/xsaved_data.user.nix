# 目的: xsaved のデータ置き場。ユーザーの data_dir に、データ用ディスクの subvol（ユーザーの表の data_subvolume）をマウントする。
name:
{
  pkgs,
  inputs,
  host,
  ...
}:
let
  user = builtins.head (builtins.filter (u: u.name == name) host.users);
  xsaved_base = import ./xsaved_base.nix { inherit inputs pkgs user; };
in
if !(xsaved_base.values ? data_subvolume) then
  builtins.throw "xsaved_data: user selects xsaved_data but has no data_subvolume in its xsaved attribute set"
else if !xsaved_base.check_mount then
  builtins.throw "xsaved_data: check_mount must be true when mounting data_subvolume"
# 手で subvol を作る前でも起動できるよう nofail にする。書き込み前の mount 確認は xsaved が行う（check_mount）。
else
  {
    fileSystems.${xsaved_base.data_dir} = {
      device = host.data_device;
      fsType = "btrfs";
      options = [
        ("subvol=" + xsaved_base.values.data_subvolume)
        "noatime"
        "compress=zstd"
        "nofail"
      ];
    };
  }
