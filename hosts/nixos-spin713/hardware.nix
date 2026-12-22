# nixos-spin713 の実機の設定。
{ config, lib, pkgs, modulesPath, ... }:
let
  nixUuid = "35e48f86-290c-43f3-9567-f677f2f98a4e";
  swapDevice = "/dev/disk/by-uuid/ad09652b-13f2-455f-8614-1488908f71dd";
in
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules =
    [ "xhci_pci" "dwc3_pci" "usb_storage" "sd_mod" "sdhci_pci" ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModulePackages = [ ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelParams = [ "mem_sleep_default=s2idle" ];

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/dc4c4fad-614c-44d5-95b8-56d0307cc5fa";
    fsType = "ext4";
    options = [ "noatime" ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/C66B-7BC1";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };

  fileSystems."/nix" = {
    device = "/dev/disk/by-uuid/" + nixUuid;
    fsType = "ext4";
    options = [ "noatime" ];
  };

  swapDevices = [ { device = swapDevice; } ];

  # 復帰直後の media change で /nix が読めなくなるのを防ぎ（docs/architecture/spin713-sd-resume.md）、
  # usb-storage 既定の HDD 扱い（rotational=1）と 2 MiB 先読みをフラッシュ向けの値に直す。
  services.udev.extraRules =
    (
      "ACTION==\"add|change\", SUBSYSTEM==\"block\", ENV{DEVTYPE}==\"partition\", ENV{ID_FS_UUID}==\""
      + nixUuid
    )
    + ''
      ", ATTRS{idVendor}=="05e3", ATTRS{idProduct}=="0747", ATTR{../device/scsi_disk/*/manage_system_start_stop}="1", ATTR{../queue/rotational}="0", ATTR{../queue/read_ahead_kb}="128"
    '';

  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];
  boot.extraModprobeConfig = ''
    options snd-intel-dspcfg dsp_driver=4
  '';
  environment.systemPackages = [ pkgs.sof-firmware ];

  # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
  # (the default) this is the recommended approach. When using systemd-networkd it's
  # still possible to use this option, but it's recommended to use it in conjunction
  # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.enp0s20f0u1.useDHCP = lib.mkDefault true;
  # networking.interfaces.wlp1s0.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode =
    lib.mkDefault config.hardware.enableRedistributableFirmware;
}
