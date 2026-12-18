bluetooth <= {
  unsafe("bluetooth.nix"),
  nixos.hardware.bluetooth.enable = true,
  nixos.hardware.bluetooth.powerOnBoot = true
}
droidcam <= {
  unsafe("droidcam.nix"),
  nixos.programs.droidcam.enable = true,
  pkgs.android-tools in nixos.environment.systemPackages
}
keyd <= { unsafe("keyd.nix") }
printing <= {
  nixos.services.printing.enable = true,
  pkgs.gutenprint in nixos.services.printing.drivers,
  nixos.services.avahi.enable = true,
  nixos.services.avahi.nssmdns4 = true,
  nixos.services.avahi.openFirewall = true
}
