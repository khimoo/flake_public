# 手段: Zoom でビデオ会議をする。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.zoom-us;
          desktop = "Zoom.desktop";
          mime = [
            "x-scheme-handler/zoommtg"
            "x-scheme-handler/zoomus"
          ];
        };
      }
    ];
}
