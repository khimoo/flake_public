# nixos-desktop の実機に固定の NixOS 設定。利用目的の選び方によらず入る。
{ pkgs, ... }:
{
  imports = [ ./hardware.nix ];
  boot.kernelParams = [ "btusb.enable_autosuspend=n" ];
  boot.supportedFilesystems = [ "btrfs" ];
  environment.systemPackages = [ pkgs.btrfs-progs ];
}
