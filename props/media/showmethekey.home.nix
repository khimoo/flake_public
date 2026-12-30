# 手段: showmethekey で、押したキーを画面に表示する。
{ pkgs, ... }:
{
  local.gui_apps.showmethekey = [
    {
      pkg = pkgs.showmethekey;
      gpu = "main";
    }
  ];
}
