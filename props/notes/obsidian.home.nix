# 目的: Obsidian で memex の vault を開く。
{
  config,
  inputs,
  pkgs,
  ...
}:
{
  xdg.mimeApps.defaultApplications."x-scheme-handler/obsidian" = "obsidian.desktop";
  services.memex.obsidian = {
    enable = true;
    installPackage = false;
  };
  local.gui_apps.obsidian = [
    {
      # memex-nix の Home Manager モジュールが入れるものと同じ、git を含むラッパー。
      pkg = import "${inputs.memex-nix}/nix/obsidian.nix" {
        inherit pkgs;
        syncEnabled = config.services.memex.sync.enable;
      };
      gpu = "main";
      bin = "obsidian";
      chromium = true;
    }
  ];
}
