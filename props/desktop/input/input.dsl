ime_toggle_key(m) <= {
  nixos.unsafe(m) ```nix
    import ./ime_toggle_key.nixos.nix
  ```,
  keyd(m)
}
japanese_input(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./japanese_input.home.nix
  ```,
  gui(m, u),
  home.i18n.inputMethod.type(m, u) = "fcitx5",
  home.i18n.inputMethod.enable(m, u) = true,
  home.i18n.inputMethod.fcitx5.waylandFrontend(m, u) = true
}
japanese_input_wslg(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./japanese_input_wslg.home.nix
  ```,
  account.linger(m, u) = true,
  japanese_input(m, u),
  home.systemd.user.services.fcitx5-daemon.Service.Restart(m, u) = "always",
  home.systemd.user.services.fcitx5-daemon.Service.RestartSec(m, u) = 3
}
twindesk(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./twindesk.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./twindesk.nixos.nix
  ```,
  gui_apps(m, u), keyd(m), gui(m, u), bluetooth(m),
  nixos.programs.twindesk.enable(m) = true,
  nixos.programs.twindesk.user(m) = u
}
