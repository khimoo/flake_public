# 道具: NetworkManager のトレイ アプレット。
{
  needs = [ "nixos_system" ];
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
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
        };
      }
    ];
}
