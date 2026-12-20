brave <= {
  @hm.unsafe ```nix
    import ./brave.home.nix
  ```,
  gui,
  @hm.programs.brave.enable = true
}
firefox <= {
  @hm.unsafe ```nix
    import ./firefox.home.nix
  ```,
  gui,
  @hm.programs.firefox.enable = true,
  @hm.programs.firefox.configPath = ".mozilla/firefox"
}
google_chrome <= {
  gui,
  pkgs.google-chrome in @hm.home.packages
}
teams_dispatcher <= {
  @hm.unsafe ```nix
    import ./teams_dispatcher.home.nix
  ```,
  web_browsing, gui
}
web_browsing <= {
  @hm.unsafe ```nix
    import ./web_browsing.home.nix
  ```,
  zen_browser, firefox, brave, google_chrome,
  @hm.xdg.mimeApps.enable = true
}
zen_browser <= {
  @hm.unsafe ```nix
    import ./zen_browser.home.nix
  ```,
  gui
}
