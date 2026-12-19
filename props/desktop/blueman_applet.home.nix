# 道具: Bluetooth のトレイ アプレットと管理画面 Blueman。
{ ... }:
{
  local.niri_config.blueman_applet = [
    {
      startup = [ [ "blueman-applet" ] ];
      window_rules = [
        ''
          window-rule {
              match app-id="blueman-manager"
              open-floating true
          }''
      ];
    }
  ];
}
