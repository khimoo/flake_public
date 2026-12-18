# 道具: 通知デーモン swaync（SwayNotificationCenter）。
# 設定は /etc/xdg/swaync/config.json に置き、Niri のセッション開始時に起動する。
# 通知の左クリックで既定の操作を実行し、Waybar のアイコンから通知履歴パネル（Control Center）を開閉する。
let
  _CONFIG_JSON = ''
    {
      "positionX": "right",
      "positionY": "top",
      "control-center-positionX": "right",
      "control-center-positionY": "top",
      "layer": "overlay",
      "control-center-layer": "top",
      "layer-shell": true,
      "timeout": 8,
      "timeout-low": 5,
      "timeout-critical": 0,
      "hide-on-clear": true,
      "hide-on-action": true,
      "notification-2fa-action": true,
      "notification-inline-replies": false,
      "widgets": [
        "title",
        "dnd",
        "notifications"
      ],
      "widget-config": {
        "title": {
          "text": "Notifications",
          "clear-all-button": true,
          "button-text": "Clear All"
        },
        "dnd": {
          "text": "Do Not Disturb"
        }
      }
    }
  '';
in
{
  needs = [ "nixos_system" ];
  nixos =
    { }:
    {
      environment.etc."xdg/swaync/config.json".text = _CONFIG_JSON;
    };
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          startup = [
            [
              "swaync"
              "--config"
              "/etc/xdg/swaync/config.json"
            ]
          ];
          layer_rules = [
            ''
              layer-rule {
                  match namespace="^swaync-notification-window$"
                  block-out-from "screencast"
              }''
            ''
              layer-rule {
                  match namespace="^swaync-control-center$"
                  block-out-from "screencast"
              }''
          ];
        };
      }
    ];
}
