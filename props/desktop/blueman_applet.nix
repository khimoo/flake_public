# 道具: Bluetooth のトレイ アプレットと管理画面 Blueman。
{
  needs = [ "nixos_system" ];
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          startup = [ [ "blueman-applet" ] ];
          window_rules = [
            ''
              window-rule {
                  match app-id="blueman-manager"
                  open-floating true
              }''
          ];
        };
      }
    ];
}
