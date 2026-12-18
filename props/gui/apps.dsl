bitwarden <= { unsafe("bitwarden.nix"), gui_apps }
google_clasp <= {
  unsafe("google_clasp.nix"),
  pkgs.google-clasp in home.home.packages
}
onlyoffice <= { unsafe("onlyoffice.nix"), gui_apps }
rclone <= {
  unsafe("rclone.nix"),
  pkgs.rclone in home.home.packages
}
slack <= {
  unsafe("slack.nix"),
  gui,
  pkgs.slack in home.home.packages,
  home.xdg.mimeApps.enable = true
}
zoom <= { unsafe("zoom.nix"), gui_apps }
