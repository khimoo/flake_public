{ lib, pkgs }:
{
  needs = [
    "nixos_system"
    "local_kvm"
  ];
  public =
    { host }:
    {
      domain = host.windows_vm_domain or null;
      boot_timeout = host.windows_vm_boot_timeout or 600;
    };
  nixos =
    { }:
    {
      virtualisation.spiceUSBRedirection.enable = true;
      virtualisation.libvirtd.enable = true;
      # virtiofs を共有する VM は suspend から復元できず、保存ファイルがルートを埋める。
      virtualisation.libvirtd.onShutdown = "shutdown";
      # VM は使うときだけランチャーで起動する。
      virtualisation.libvirtd.onBoot = "ignore";
      virtualisation.libvirtd.qemu.package = pkgs.qemu_kvm;
      virtualisation.libvirtd.qemu.runAsRoot = true;
      virtualisation.libvirtd.qemu.swtpm.enable = true;
      virtualisation.libvirtd.qemu.vhostUserPackages = [ pkgs.virtiofsd ];
      environment.etc."ovmf/edk2-x86_64-secure-code.fd".source =
        "${pkgs.qemu_kvm}/share/qemu/edk2-x86_64-secure-code.fd";
      environment.etc."ovmf/edk2-i386-vars.fd".source = "${pkgs.qemu_kvm}/share/qemu/edk2-i386-vars.fd";
      programs.virt-manager.enable = true;
      systemd.services.libvirt-network-autostart = {
        description = "Enable autostart for libvirt default network";
        after = [ "libvirtd.service" ];
        requires = [ "libvirtd.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe' pkgs.libvirt "virsh"} net-autostart default";
          RemainAfterExit = "yes";
        };
      };
    };
  user_nixos =
    { user }:
    {
      users.users.${user.name}.extraGroups = [ "libvirtd" ];
    };
}
