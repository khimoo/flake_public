# 道具: Quickshell 製の統合スタートメニュー兼通知ハブ（常駐バー無し）を、全画面の layer-shell として開く。
# 普段は作業ウィンドウのみを表示し、Super 単押しまたは Mod+D で
# 左: 6 タブ検索（All / Windows / Files / Clipboard / Vault / Notify + 電卓・Web 検索）
# 右: 時計・電池・ワークスペース・ディスプレイ配置・音量・明るさ・システムトレイ・電源ボタン
# を 1 枚のフローティング画面にまとめて開く。通知ポップアップも同じ Quickshell が右上に控えめに出す。
# desktop は niri_overlay を使う。この定義は niri_overlay から戻すときのために残している。
{ ... }:
{
  local.niri_config.quickshell_hub = [
    {
      binds = [
        "Mod pass-through=false { release { spawn \"qs-hub-toggle\"; }; }"
        "Mod+D { spawn \"qs-hub-toggle\"; }"
      ];
      layer_rules = [
        ''
          layer-rule {
              match namespace="^quickshell-hub$"
              block-out-from "screencast"
          }''
      ];
    }
  ];
}
