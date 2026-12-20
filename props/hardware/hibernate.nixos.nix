# 復帰元は、ホストの swap_device が指すディスク上のスワップにする。そのスワップはホストの hardware.nix が有効にする。
{ host, ... }:
{
  boot.resumeDevice = host.swap_device;
}
