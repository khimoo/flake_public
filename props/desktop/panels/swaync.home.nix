# 道具: 通知デーモン swaync（SwayNotificationCenter）。
# 設定は /etc/xdg/swaync/config.json に置き、Niri のセッション開始時に起動する。
# 通知の左クリックで既定の操作を実行し、Waybar のアイコンから通知履歴パネル（Control Center）を開閉する。
{ config, ... }:
{
  local.niri_config.swaync = [
    {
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
    }
  ];
}
