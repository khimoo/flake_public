bluetooth <= {
  unsafe("bluetooth.nixos.nix"),
  nixos.hardware.bluetooth.enable = true,
  nixos.hardware.bluetooth.powerOnBoot = true
}
droidcam <= {
  nixos.programs.droidcam.enable = true,
  pkgs.android-tools in nixos.environment.systemPackages,
  assume("nixos_system")
}
keyd <= { unsafe("keyd.nixos.nix"), assume("nixos_system") }
printing <= {
  nixos.services.printing.enable = true,
  pkgs.gutenprint in nixos.services.printing.drivers,
  nixos.services.avahi.enable = true,
  nixos.services.avahi.nssmdns4 = true,
  nixos.services.avahi.openFirewall = true
}
