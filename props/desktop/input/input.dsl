ime_toggle_key <= {
  @system.unsafe ```nix
    import ./ime_toggle_key.nixos.nix
  ```,
  keyd
}
japanese_input <= {
  @hm.unsafe ```nix
    import ./japanese_input.home.nix
  ```,
  gui,
  @hm.i18n.inputMethod.type = "fcitx5",
  @hm.i18n.inputMethod.enable = true,
  @hm.i18n.inputMethod.fcitx5.waylandFrontend = true
}
japanese_input_wslg <= {
  @hm.unsafe ```nix
    import ./japanese_input_wslg.home.nix
  ```,
  @account.linger = true,
  japanese_input,
  @hm.systemd.user.services.fcitx5-daemon.Service.Restart = "always",
  @hm.systemd.user.services.fcitx5-daemon.Service.RestartSec = 3
}
twindesk <= {
  @hm.unsafe ```nix
    import ./twindesk.home.nix
  ```,
  @system.unsafe ```nix
    import ./twindesk.nixos.nix
  ```,
  gui_apps, keyd, gui, bluetooth,
  @system.programs.twindesk.enable = true
}
