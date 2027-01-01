brave(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./brave.home.nix
  ```,
  gui_apps(m, u),
  home.programs.brave.enable(m, u) = true
}
firefox(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./firefox.home.nix
  ```,
  gui_apps(m, u),
  home.programs.firefox.enable(m, u) = true,
  home.programs.firefox.configPath(m, u) = ".mozilla/firefox"
}
google_chrome(m, u) <= {
  gui_apps(m, u),
  home.local.gui_apps.google_chrome.pkg(m, u) = pkgs.google-chrome,
  home.local.gui_apps.google_chrome.gpu(m, u) = "main",
  home.local.gui_apps.google_chrome.bin(m, u) = "google-chrome-stable",
  home.local.gui_apps.google_chrome.chromium(m, u) = true
}
teams_dispatcher(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./teams_dispatcher.home.nix
  ```,
  web_browsing(m, u), gui_apps(m, u),
  home.local.gui_apps.junction.pkg(m, u) = pkgs.junction,
  home.local.gui_apps.junction.gpu(m, u) = "main",
  home.local.gui_apps.teams_for_linux.pkg(m, u) = pkgs.teams-for-linux,
  home.local.gui_apps.teams_for_linux.gpu(m, u) = "main",
  home.local.gui_apps.teams_for_linux.bin(m, u) = "teams-for-linux",
  home.local.gui_apps.teams_for_linux.chromium(m, u) = true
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
  gui_apps(m, u)
}
