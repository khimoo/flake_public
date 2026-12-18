# 手段: showmethekey で、押したキーを画面に表示する。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.showmethekey;
        };
      }
    ];
}
