# 手段: Minecraft で遊ぶ（Prism Launcher と、インスタンスのバックアップ）。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.prismlauncher;
        };
      }
    ];
}
