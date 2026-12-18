{ lib, pkgs }:
{
  public =
    { }:
    {
      command = lib.getExe' pkgs.firefox "firefox";
      desktop = "firefox.desktop";
    };
  # XDG の既定パスへの変更には、各マシンの既存プロファイルの手動移動が必要。
  home =
    { browser_common }:
    let
      extensions = browser_common.extensions;
      extensions' = extensions // {
        "treestyletab@piro.sakura.ne.jp" = "tree-style-tab";
        "langpack-ja@firefox.mozilla.org" = "japanese-language-pack-1";
        "newtaboverride@agenedia.com" = "new-tab-override";
      };
      settings = browser_common.settings;
      settings' = settings // {
        "sidebar.verticalTabs" = true;
      };
    in
    {
      programs.firefox.profiles.default = {
        isDefault = true;
        settings = settings';
      };
      programs.firefox.policies.ExtensionSettings = builtins.mapAttrs (_: slug: {
        installation_mode = "normal_installed";
        install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
      }) extensions';
    };
}
