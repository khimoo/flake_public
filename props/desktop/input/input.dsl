ime_toggle_key <= { unsafe("ime_toggle_key.nixos.nix"), keyd, japanese_input, assume("nixos_system") }
japanese_input <= {
  unsafe("japanese_input.home.nix"),
  gui,
  home.i18n.inputMethod.type = "fcitx5",
  home.i18n.inputMethod.enable = true,
  home.i18n.inputMethod.fcitx5.waylandFrontend = true
}
japanese_input_wslg <= {
  unsafe("japanese_input_wslg.home.nix"), unsafe("japanese_input_wslg.user.nix"),
  japanese_input,
  home.systemd.user.services.fcitx5-daemon.Service.Restart = "always",
  home.systemd.user.services.fcitx5-daemon.Service.RestartSec = 3,
  assume("runs_in_wsl")
}
twindesk <= {
  unsafe("twindesk.home.nix"), unsafe("twindesk.nixos.nix"),
  gui_apps, keyd, gui, bluetooth,
  nixos.programs.twindesk.enable = true,
}
xkb <= { }
