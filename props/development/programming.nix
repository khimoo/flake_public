# 利用目的（趣味）: プログラムを書く。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.typst;
        };
      }
    ];
}
