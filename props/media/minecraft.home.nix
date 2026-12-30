# 手段: Minecraft で遊ぶ（Prism Launcher と、インスタンスのバックアップ）。
{ pkgs, ... }:
{
  local.gui_apps.minecraft = [
    {
      pkg = pkgs.prismlauncher;
      gpu = "main";
    }
  ];
  programs.prismlauncher = {
    enable = true;
    # local.gui_apps が入れる。
    package = null;
    settings = {
      Language = "ja";
      ApplicationTheme = "dark";
      IconTheme = "flat";
      # ゲームの間、ほかの GPU の処理を待たせる（gamemode.home.nix）。
      EnableFeralGamemode = true;
      # nixpkgs のラッパーが渡す Java から、Minecraft の版に合うものを選ぶ。
      AutomaticJavaSwitch = true;
      AutomaticJavaDownload = false;
    };
  };
}
