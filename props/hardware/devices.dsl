bluetooth <= {
  @system.unsafe ```nix
    import ./bluetooth.nixos.nix
  ```,
  @system.hardware.bluetooth.enable = true,
  @system.hardware.bluetooth.powerOnBoot = true
}
droidcam <= {
  @system.programs.droidcam.enable = true,
  pkgs.android-tools in @system.environment.systemPackages
}
internal_keyboard <= {
  @system.unsafe ```nix
    import ./internal_keyboard.nixos.nix
  ```,
  keyd, ime_toggle_key
}
keyd <= {
  @system.unsafe ```nix
    import ./keyd.nixos.nix
  ```
}
mouse_turbo <= {
  @system.unsafe ```nix
    import ./mouse_turbo.nixos.nix
  ```,
  keyd
}
printing <= {
  @system.services.printing.enable = true,
  pkgs.gutenprint in @system.services.printing.drivers,
  @system.services.avahi.enable = true,
  @system.services.avahi.nssmdns4 = true,
  @system.services.avahi.openFirewall = true
}
