bitwarden(m, u) <= {
  gui_apps(m, u),
  home.local.gui_apps.bitwarden.pkg(m, u) = pkgs.bitwarden-desktop,
  home.local.gui_apps.bitwarden.gpu(m, u) = "compositor",
  home.local.gui_apps.bitwarden.bin(m, u) = "bitwarden",
  home.local.gui_apps.bitwarden.chromium(m, u) = true
}
google_clasp(m, u) <= {
  pkgs.google-clasp in home.home.packages(m, u)
}
onlyoffice(m, u) <= {
  gui_apps(m, u),
  home.local.gui_apps.onlyoffice.pkg(m, u) = pkgs.onlyoffice-desktopeditors,
  home.local.gui_apps.onlyoffice.gpu(m, u) = "main",
  home.local.gui_apps.onlyoffice.desktop(m, u) = "onlyoffice-desktopeditors.desktop",
  home.local.gui_apps.onlyoffice.mime(m, u) = [
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    "application/vnd.ms-excel"
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    "application/msword"
    "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    "application/vnd.ms-powerpoint"
  ]
}
rclone(m, u) <= {
  pkgs.rclone in home.home.packages(m, u)
}
slack(m, u) <= {
  gui(m, u), gui_apps(m, u),
  home.local.gui_apps.slack.pkg(m, u) = pkgs.slack,
  home.local.gui_apps.slack.gpu(m, u) = "compositor",
  home.local.gui_apps.slack.bin(m, u) = "slack",
  home.local.gui_apps.slack.desktop(m, u) = "slack.desktop",
  home.local.gui_apps.slack.mime(m, u) = ["x-scheme-handler/slack"],
  home.local.gui_apps.slack.wayland(m, u) = true
}
zoom(m, u) <= {
  gui_apps(m, u),
  home.local.gui_apps.zoom.pkg(m, u) = pkgs.zoom-us,
  home.local.gui_apps.zoom.gpu(m, u) = "main",
  home.local.gui_apps.zoom.desktop(m, u) = "Zoom.desktop",
  home.local.gui_apps.zoom.mime(m, u) = ["x-scheme-handler/zoommtg", "x-scheme-handler/zoomus"]
}
