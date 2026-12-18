# 利用目的（仕事）: AI を使わずにプログラムを書く（AI を使えない会社のホストで選ぶ）。AI を使える職場になったら、このコンポーネントを消して programming を選ぶ。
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
