{ pkgs, ... }:
{
  local.gui_apps.google_chrome = [
    {
      pkg = pkgs.google-chrome;
      gpu = "main";
      bin = "google-chrome-stable";
      chromium = true;
    }
  ];
}
