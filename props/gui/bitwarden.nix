# 道具: Bitwarden（パスワード管理）のデスクトップアプリ。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.bitwarden-desktop;
        };
      }
    ];
}
