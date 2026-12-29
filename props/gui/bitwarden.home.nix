# 道具: Bitwarden（パスワード管理）のデスクトップアプリ。
{ pkgs, ... }:
{
  local.gui_apps.bitwarden = [
    {
      pkg = pkgs.bitwarden-desktop;
      gpu = "compositor";
      bin = "bitwarden";
      chromium = true;
    }
  ];
}
