name:
{ host, ... }:
let
  user = builtins.head (builtins.filter (u: u.name == name) host.users);
in
{
  # 手で subvol を作る前でも起動できるよう nofail にする。書き込み前の mount 確認は mimikopi が行う。
  fileSystems."${user.home}/.local/share/mimikopi" = {
    device = host.data_device;
    fsType = "btrfs";
    options = [
      "subvol=${host.mimikopi_data_subvolume}"
      "noatime"
      "compress=zstd"
      "nofail"
    ];
  };
}
