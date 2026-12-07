# 道具: Quickshell 製の統合スタートメニュー兼通知ハブ（常駐バー無し）を、全画面の layer-shell として開く。
# 普段は作業ウィンドウのみを表示し、Super 単押しまたは Mod+D で
# 左: 6 タブ検索（All / Windows / Files / Clipboard / Vault / Notify + 電卓・Web 検索）
# 右: 時計・電池・ワークスペース・ディスプレイ配置・音量・明るさ・システムトレイ・電源ボタン
# を 1 枚のフローティング画面にまとめて開く。通知ポップアップも同じ Quickshell が右上に控えめに出す。
# desktop は niri_overlay を使う。この定義は niri_overlay から戻すときのために残している。
requires = ["quickshell_hub_base", "niri_config"]
needs = ["nixos_system"]

_HUB_TOGGLE_SH = """sock="${XDG_RUNTIME_DIR:?}/qs-hub/toggle.sock"
# Dev モードで旧 QML を使う場合も、従来の IPC で開閉できるようにする。
if [[ ! -S "$sock" ]]; then
  exec qs -c hub ipc call hub toggle
fi
# 送信後に応答が途切れても再送しない。二度開閉して元に戻るのを防ぐ。
reply=$(printf 'toggle\\n' | nc -U -w 1 "$sock")
[[ "$reply" == ok ]]
"""

def config():
    hub_toggle = shellApp("qs-hub-toggle", [pkg("libressl.nc"), pkg("quickshell")], _HUB_TOGGLE_SH)
    return {"nixos": {
        "environment.systemPackages": [hub_toggle],
        "systemd.user.services.quickshell-hub": {
            "description": "Quickshell start menu and notification hub",
            "wantedBy": ["graphical-session.target"],
            "partOf": ["graphical-session.target"],
            "after": ["graphical-session.target"],
            # セッション本来の PATH（zen-beta や per-user パッケージを含む）を上書きしないよう無効化する。
            "enableDefaultPath": False,
            "unitConfig": {"ConditionEnvironment": "WAYLAND_DISPLAY"},
            "serviceConfig": {
                "ExecStart": concat(exe("quickshell", "qs"), " -c hub"),
                "RuntimeDirectory": "qs-hub",
                "RuntimeDirectoryMode": "0700",
                "Restart": "on-failure",
                "RestartSec": 2,
            },
        },
    }}

def writes(niri_config):
    return [write(
        niri_config,
        binds = [
            'Mod pass-through=false { release { spawn "qs-hub-toggle"; }; }',
            'Mod+D { spawn "qs-hub-toggle"; }',
        ],
        # 画面共有（Zoom / Discord / OBS）中にスタートメニュー（Vault・クリップボード履歴含む）が映り込むのを防ぐ。
        layer_rules = ['layer-rule {\n    match namespace="^quickshell-hub$"\n    block-out-from "screencast"\n}'],
    )]
