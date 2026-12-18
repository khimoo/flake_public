# 目的: Obsidian で memex の vault を開く。
{
  writes =
    { memex }:
    [
      {
        target = "memex";
        value = {
          obsidian = true;
        };
      }
    ];
  home =
    { }:
    {
      xdg.mimeApps.defaultApplications."x-scheme-handler/obsidian" = "obsidian.desktop";
    };
}
