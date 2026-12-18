brave <= {
  unsafe("brave.nix"),
  gui,
  home.programs.brave.enable = true
}
browser_common <= { unsafe("browser_common.nix") }
firefox <= {
  unsafe("firefox.nix"),
  browser_common, gui,
  home.programs.firefox.enable = true,
  home.programs.firefox.configPath = ".mozilla/firefox"
}
google_chrome <= {
  gui,
  pkgs.google-chrome in home.home.packages
}
teams_dispatcher <= { unsafe("teams_dispatcher.nix"), web_browsing, gui }
web_browsing <= {
  unsafe("web_browsing.nix"),
  zen_browser, firefox, brave, google_chrome,
  home.xdg.mimeApps.enable = true
}
zen_browser <= { unsafe("zen_browser.nix"), browser_common, gui }
