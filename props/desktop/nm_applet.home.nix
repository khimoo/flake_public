# 道具: NetworkManager のトレイ アプレット。
{ ... }:
{
  local.niri_config.nm_applet = [
    {
      startup = [
        [
          "nm-applet"
          "--indicator"
        ]
      ];
      window_rules = [
        ''
          window-rule {
              match app-id="^nm-connection-editor$"
              open-floating true
          }''
      ];
    }
  ];
}
