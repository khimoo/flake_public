# nixos-desktop の実機の設定。nixos-generate-config の出力に、ブートローダーとカーネルの引数を足している。
{ config, lib, pkgs, modulesPath, ... }:

{
  imports =
    [ (modulesPath + "/installer/scan/not-detected.nix")
    ];

  # 既定の LTS を使う。7.1 系は X399 の ACPI S5 バグを踏み、poweroff で電源が切れなかった。
  # linuxPackages_latest に上げる前に、実機で電源が切れることを確かめる。詳細: docs/architecture/kernel-pin.md
  boot.initrd.availableKernelModules = [ "xhci_pci" "ahci" "nvme" "usbhid" "usb_storage" "sd_mod" ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ "kvm-amd" ];
  boot.extraModulePackages = [ ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelParams = [
    "btusb.enable_autosuspend=n"
    # 液タブは信号が無いと約 0.4 秒の切断を繰り返し、そのたびに Niri と kanshi が画面を並べ直す。
    # 1.5 秒以内に同じ画面が戻る切断を無視する。RX 6600 の HDMI の端子だけに効き、DisplayPort からの変換には効かない。
    "amdgpu.hdmi_hpd_debounce_delay_ms=1500"
  ];

  fileSystems."/" =
    { device = "/dev/disk/by-uuid/ba34f80b-e2bf-4c8e-9c49-39451eef7433";
      fsType = "ext4";
    };

  fileSystems."/boot" =
    { device = "/dev/disk/by-uuid/C07A-CF4E";
      fsType = "vfat";
      options = [ "fmask=0077" "dmask=0077" ];
    };

  swapDevices =
    [ { device = "/dev/disk/by-uuid/8143f14e-9210-4ddf-98a8-7421497e208f"; }
    ];

  # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
  # (the default) this is the recommended approach. When using systemd-networkd it's
  # still possible to use this option, but it's recommended to use it in conjunction
  # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.enp5s0.useDHCP = lib.mkDefault true;
  # networking.interfaces.wlp6s0.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

}
