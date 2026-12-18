# 利用目的（趣味）: 音楽を作る・耳コピする。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.transcribe;
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.vmpk;
        };
      }
    ];
}
