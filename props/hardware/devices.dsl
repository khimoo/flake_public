bluetooth(m) <= {
  nixos.hardware.bluetooth.settings.General.Enable(m) = "Source,Sink,Media,Socket",
  nixos.hardware.bluetooth.settings.General.ControllerMode(m) = "dual",
  nixos.hardware.bluetooth.settings.General.FastConnectable(m) = "true",
  nixos.hardware.bluetooth.settings.General.Experimental(m) = "true",
  nixos.hardware.bluetooth.settings.Policy.AutoEnable(m) = "true",
  nixos.hardware.bluetooth.enable(m) = true,
  nixos.hardware.bluetooth.powerOnBoot(m) = true
}
droidcam(m) <= {
  nixos.programs.droidcam.enable(m) = true,
  pkgs.android-tools in nixos.environment.systemPackages(m)
}
internal_keyboard(m) <= {
  nixos.unsafe(m) ```nix
    import ./internal_keyboard.nixos.nix
  ```,
  keyd(m), ime_toggle_key(m),
  # IME の切り替えキーは内蔵でも外付けと揃える。
  nixos.services.keyd.keyboards.internal.settings.alt.space(m) = "katakanahiragana"
}
keyd(m) <= {
  nixos.services.keyd.enable(m) = true,
  # ほかの規則が -<ID> で除外しない、すべてのキーボード。
  "*" in nixos.services.keyd.keyboards.default.ids(m)
}
mouse_turbo(m) <= {
  nixos.unsafe(m, turbo_interval_ms(m)) ```nix
    import ./mouse_turbo.nixos.nix
  ```,
  keyd(m)
}
printing(m) <= {
  nixos.services.printing.enable(m) = true,
  pkgs.gutenprint in nixos.services.printing.drivers(m),
  nixos.services.avahi.enable(m) = true,
  nixos.services.avahi.nssmdns4(m) = true,
  nixos.services.avahi.openFirewall(m) = true
}
removable_media(m) <= {
  nixos.services.udisks2.enable(m) = true,
  nixos.services.gvfs.enable(m) = true
}
