# 道具: キー 1 回で開閉する全画面オーバーレイ（qml-overlay-compositor）。中は入れ子の Wayland コンポジタで、
# Quickshell ハブ、付箋、Thunderbird、Discord、下書き用の Neovim、TwinDesk のスマホの状態をカードとして並べる
# （modules/home-manager/gui/qml-overlay/shell.qml）。
# 通知は外側の Niri に常駐する Quickshell（notifications.qml）が受け、オーバーレイを閉じていても右上にポップアップを出す。
# 全画面の layer-shell のハブ（quickshell_hub）に戻すときは、desktop.star の qml_overlay を quickshell_hub に替える。
requires = ["quickshell_hub_base", "niri_config", "gui_apps", "dotfiles_mode", "ng"]
needs = ["nixos_system"]

_SHELL_DIR = "modules/home-manager/gui/qml-overlay"

_SHELL_FILES = ["shell.qml", "TwinDeskCard.qml"]

_START_SH = """config="${XDG_CONFIG_HOME:-$HOME/.config}/qml-overlay-compositor/shell.qml"
[[ -e "$config" ]] || config=/etc/xdg/qml-overlay-compositor/shell.qml
exec qml-overlay-compositor --config "$config"
"""

_NOTIFY_CTL_SH = """reply=$(printf '%s\\n' "$1" | nc -U -w 1 "${XDG_RUNTIME_DIR:?}/qs-hub-notify/notify.sock")
[[ "$reply" == ok ]]
"""

def _overlay_pkg():
    return inputPkg("qml-overlay-compositor", "default")

def config(quickshell_hub_base):
    start = shellApp("qml-overlay-start", [_overlay_pkg()], _START_SH)
    nixos = {
        "environment.systemPackages": [
            _overlay_pkg(),
            # ハブのカードの NotificationMirror.qml が通知のプロセスへ操作を送る。
            shellApp("qs-hub-notify-ctl", [pkg("libressl.nc")], _NOTIFY_CTL_SH),
        ],
        "systemd.user.services.qml-overlay-compositor": {
            "description": "Full-screen overlay of cards (qml-overlay-compositor)",
            "wantedBy": ["graphical-session.target"],
            "partOf": ["graphical-session.target"],
            "after": ["graphical-session.target"],
            # カードのアプリはセッション本来の PATH（per-user パッケージを含む）から探す。
            "enableDefaultPath": False,
            "unitConfig": {"ConditionEnvironment": "WAYLAND_DISPLAY"},
            # TwinDeskCard.qml が XMLHttpRequest で $XDG_RUNTIME_DIR/twindesk-status.json を読む。
            "environment": {"QML_XHR_ALLOW_FILE_READ": "1"},
            "serviceConfig": {
                "ExecStart": concat(start, "/bin/qml-overlay-start"),
                "Restart": "on-failure",
                "RestartSec": 2,
            },
        },
        "systemd.user.services.quickshell-notifications": {
            "description": "Quickshell notification server and popups",
            "wantedBy": ["graphical-session.target"],
            "partOf": ["graphical-session.target"],
            "after": ["graphical-session.target"],
            "enableDefaultPath": False,
            "unitConfig": {"ConditionEnvironment": "WAYLAND_DISPLAY"},
            "serviceConfig": {
                "ExecStart": concat(quickshell_hub_base.run, "/bin/qs-hub-run notifications.qml"),
                "RuntimeDirectory": "qs-hub-notify",
                "RuntimeDirectoryMode": "0700",
                "Restart": "on-failure",
                "RestartSec": 2,
            },
        },
    }
    for name in _SHELL_FILES:
        nixos[("environment", "etc", "xdg/qml-overlay-compositor/" + name, "text")] = repoText(_SHELL_DIR + "/" + name)
    return {"nixos": nixos}

def user_config(user, dotfiles_mode):
    return {"home": {
        ("xdg", "configFile", "qml-overlay-compositor", "source"): outOfStoreLink(
            user.home + "/" + dotfiles_mode.links_rel + "/qml-overlay"
        ),
    }}

def writes(niri_config, dotfiles_mode, gui_apps):
    return [
        write(
            niri_config,
            binds = [
                'Mod pass-through=false { release { spawn "qml-overlay-ctl" "toggle"; }; }',
                'Mod+D { spawn "qml-overlay-ctl" "toggle"; }',
            ],
            # 画面共有中に、カードに出ている Vault・クリップボード履歴・メールが映り込むのを防ぐ。
            layer_rules = ['layer-rule {\n    match namespace="^qml-overlay-compositor$"\n    block-out-from "screencast"\n}'],
        ),
        # 変更を反映するにはオーバーレイを再起動し、カードのアプリも起動し直すことになるので、自動では読み直さない。
        write(
            dotfiles_mode,
            name = "qml-overlay",
            label = "Overlay",
            store = repoPath(_SHELL_DIR),
            checkout_rel = _SHELL_DIR,
            order = 25,
        ),
        write(gui_apps, launched_elsewhere = ["sticky-notes", "thunderbird", "discord"]),
    ]
