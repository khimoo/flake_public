bitwarden(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./bitwarden.home.nix
  ```,
  gui_apps(m, u)
}
google_clasp(m, u) <= {
  pkgs.google-clasp in home.home.packages(m, u)
}
onlyoffice(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./onlyoffice.home.nix
  ```,
  gui_apps(m, u)
}
rclone(m, u) <= {
  pkgs.rclone in home.home.packages(m, u)
}
slack(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./slack.home.nix
  ```,
  gui(m, u),
  pkgs.slack in home.home.packages(m, u),
  home.xdg.mimeApps.enable(m, u) = true
}
zoom(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./zoom.home.nix
  ```,
  gui_apps(m, u)
}
