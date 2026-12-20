bitwarden <= {
  @hm.unsafe ```nix
    import ./bitwarden.home.nix
  ```,
  gui_apps
}
google_clasp <= {
  pkgs.google-clasp in @hm.home.packages
}
onlyoffice <= {
  @hm.unsafe ```nix
    import ./onlyoffice.home.nix
  ```,
  gui_apps
}
rclone <= {
  pkgs.rclone in @hm.home.packages
}
slack <= {
  @hm.unsafe ```nix
    import ./slack.home.nix
  ```,
  gui,
  pkgs.slack in @hm.home.packages,
  @hm.xdg.mimeApps.enable = true
}
zoom <= {
  @hm.unsafe ```nix
    import ./zoom.home.nix
  ```,
  gui_apps
}
