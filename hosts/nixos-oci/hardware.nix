{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
{
  imports = [
    (modulesPath + "/virtualisation/oci-common.nix")
    (modulesPath + "/virtualisation/oci-options.nix")
  ];

  # oci-common.nix は / を by-label/nixos、/boot を by-label/ESP でマウントし、UEFI の GRUB で起動する。
  oci.efi = true;
  boot.loader.grub.configurationLimit = lib.mkForce 5;

  # パスワードを持たない管理者が id_lan でログインして sudo や --target-host switch を行えるようにする
  # （nixos-gce と同じ。nixpkgs のモジュールだけでは sudo がパスワードを求め、信頼されるのは root だけ）。
  security.sudo.wheelNeedsPassword = false;
  nix.settings.trusted-users = [ "@wheel" ];
  networking.firewall.enable = true;
  # 公開 IP の ssh は OCI のセキュリティリストで閉じる。tailnet の直接接続のために UDP 41641 は開ける。
  networking.firewall.allowedUDPPorts = [ 41641 ];

  # nixos-anywhere --flake .#nixos-oci が kexec 後に実行するディスク初期化スクリプト。
  # A1 のブートボリュームは準仮想化（virtio-scsi）の /dev/sda に出る。
  system.build.diskoScript = pkgs.writeShellScript "oci-disko" ''
    set -euo pipefail
    export PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.dosfstools
        pkgs.e2fsprogs
        pkgs.parted
        pkgs.systemd
        pkgs.util-linux
      ]
    }:$PATH
    disk=/dev/sda
    if [ ! -b "$disk" ]; then
      echo "oci-disko: boot disk $disk not found" >&2
      exit 1
    fi
    umount -R /mnt 2>/dev/null || true
    wipefs -a "$disk"
    parted -s "$disk" -- mklabel gpt \
      mkpart ESP fat32 1MiB 513MiB \
      set 1 esp on \
      mkpart nixos ext4 513MiB 100%
    udevadm settle
    mkfs.vfat -F 32 -n ESP "''${disk}1"
    mkfs.ext4 -F -L nixos "''${disk}2"
    mkdir -p /mnt
    mount -t ext4 "''${disk}2" /mnt
    mkdir -p /mnt/boot
    mount -t vfat -o umask=0077 "''${disk}1" /mnt/boot
  '';
  system.build.diskoScriptNoDeps = config.system.build.diskoScript;
}
