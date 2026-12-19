# 目的: Obsidian で memex の vault を開く。
{ ... }:
{
  xdg.mimeApps.defaultApplications."x-scheme-handler/obsidian" = "obsidian.desktop";
  local.memex = {
    obsidian = true;
  };
}
