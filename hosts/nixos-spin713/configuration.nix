# nixos-spin713 の実機に固定の NixOS 設定。利用目的の選び方によらず入る。
{ host, pkgs, ... }:
{
  imports = [ ./hardware.nix ];
  zramSwap.enable = true;
  zramSwap.memoryPercent = 100;
  # ZRAM はメモリ上でランダム読み出しが速く、一方 /nix は遅い USB SD カード上にあるため、
  # 単一ページ展開（page-cluster=0）にしつつ実行ファイルのキャッシュを優先して残す（swappiness=180）。
  boot.kernel.sysctl = {
    "vm.page-cluster" = 0;
    "vm.swappiness" = 180;
  };
  fileSystems."/nix" = {
    device = "/dev/disk/by-uuid/" + host.nix_uuid;
    fsType = "ext4";
    options = [ "noatime" ];
  };
  # 復帰直後の media change で /nix が読めなくなるのを防ぎ（docs/architecture/spin713-sd-resume.md）、
  # usb-storage 既定の HDD 扱い（rotational=1）と 2 MiB 先読みをフラッシュ向けの値に直す。
  services.udev.extraRules =
    (
      "ACTION==\"add|change\", SUBSYSTEM==\"block\", ENV{DEVTYPE}==\"partition\", ENV{ID_FS_UUID}==\""
      + host.nix_uuid
    )
    + ''
      ", ATTRS{idVendor}=="05e3", ATTRS{idProduct}=="0747", ATTR{../device/scsi_disk/*/manage_system_start_stop}="1", ATTR{../queue/rotational}="0", ATTR{../queue/read_ahead_kb}="128"
    '';
  boot.kernelParams = [ "mem_sleep_default=s2idle" ];
  services.logind.settings.Login = {
    HandleLidSwitch = "suspend-then-hibernate";
    HandleLidSwitchDocked = "suspend";
    HandleLidSwitchExternalPower = "ignore";
  };
  systemd.sleep.settings.Sleep.HibernateDelaySec = "10m";
  swapDevices = [
    {
      device = host.swap_device;
    }
  ];
  boot.resumeDevice = host.swap_device;
  services.thermald.enable = true;
  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];
  boot.extraModprobeConfig = ''
    options snd-intel-dspcfg dsp_driver=4
  '';
  environment.systemPackages = [
    pkgs.sof-firmware
    pkgs.alsa-utils
  ];
}
