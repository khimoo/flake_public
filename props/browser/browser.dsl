brave(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./brave.home.nix
  ```,
  gui(m, u),
  home.programs.brave.enable(m, u) = true
}
firefox(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./firefox.home.nix
  ```,
  gui(m, u),
  home.programs.firefox.enable(m, u) = true,
  home.programs.firefox.configPath(m, u) = ".mozilla/firefox"
}
google_chrome(m, u) <= {
  gui(m, u),
  pkgs.google-chrome in home.home.packages(m, u)
}
teams_dispatcher(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./teams_dispatcher.home.nix
  ```,
  web_browsing(m, u), gui(m, u)
}
web_browsing(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./web_browsing.home.nix
  ```,
  zen_browser(m, u), firefox(m, u), brave(m, u), google_chrome(m, u),
  home.xdg.mimeApps.enable(m, u) = true
}
zen_browser(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./zen_browser.home.nix
  ```,
  gui(m, u)
}
