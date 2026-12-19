bitwarden <= { unsafe("bitwarden.home.nix"), gui_apps }
google_clasp <= {
  pkgs.google-clasp in home.home.packages
}
onlyoffice <= { unsafe("onlyoffice.home.nix"), gui_apps, assume("x86_64_linux") }
rclone <= {
  pkgs.rclone in home.home.packages
}
slack <= {
  unsafe("slack.home.nix"),
  gui,
  pkgs.slack in home.home.packages,
  home.xdg.mimeApps.enable = true
}
zoom <= { unsafe("zoom.home.nix"), gui_apps }
