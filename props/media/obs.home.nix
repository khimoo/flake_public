{ config, ... }:
{
  local.gui_apps.obs = [
    {
      pkg = config.programs.obs-studio.finalPackage;
      gpu = "main";
      # ブラウザソースの CEF は、obs の引数を受け取る。
      chromium = true;
      bin = "obs";
      external = true;
    }
  ];
}
