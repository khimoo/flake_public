ime_toggle_key <= { unsafe("ime_toggle_key.nix"), keyd, japanese_input }
japanese_input <= {
  unsafe("japanese_input.nix"),
  gui,
  home.i18n.inputMethod.type = "fcitx5",
  home.i18n.inputMethod.enable = true,
  home.i18n.inputMethod.fcitx5.waylandFrontend = true
}
japanese_input_wslg <= {
  unsafe("japanese_input_wslg.nix"),
  japanese_input,
  home.systemd.user.services.fcitx5-daemon.Service.Restart = "always",
  home.systemd.user.services.fcitx5-daemon.Service.RestartSec = 3
}
twindesk <= {
  unsafe("twindesk.nix"),
  gui_apps, keyd, gui, bluetooth,
  nixos.programs.twindesk.enable = true,
}
xkb <= { unsafe("xkb.nix") }
