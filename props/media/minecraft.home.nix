# 手段: Minecraft で遊ぶ（Prism Launcher と、インスタンスのバックアップ）。
{ pkgs, ... }:
{
  local.gui_apps.minecraft = [
    {
      pkg = pkgs.prismlauncher;
      gpu = "main";
    }
  ];
}
