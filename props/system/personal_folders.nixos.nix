# ユーザーのホームの個人フォルダを、データ用ディスクに載せる。
# btrfs の subvol= は subvol の根しか指せないので、subvol をホームへ直接マウントする形では、ユーザーを足すたびに
# subvol を手で作ることになる。
{ host, ... }:
let
  subvolume = "@personal";
  root = "/mnt/personal";
in
{
  fileSystems.${root} = {
    device = host.data_device;
    fsType = "btrfs";
    options = [
      "subvol=${subvolume}"
      "noatime"
      "compress=zstd"
    ];
  };
}
