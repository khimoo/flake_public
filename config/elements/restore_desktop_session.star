# 目的: ローカルの Niri にログインすると、前回のウィンドウ配置（通常のワークスペースとオーバーレイ）から作業を再開する。
requires = ["niri"]
needs = ["nixos_system"]

# 通常のワークスペースで起動し直さないアプリ。オーバーレイ（niri_overlay）か XDG Autostart がログイン時に起動するもの、
# 二重に起動すると困る常駐アプリ。並べ直しの対象には残る。
_SKIP_SPAWN_APPS = [
    "discord", "Slack", "slack", "thunderbird", "org.mozilla.Thunderbird", "twindesk", "org.quickshell", "draft",
    "qml-media-pinboard", "ng-pin-edit", "Bitwarden", "bitwarden", "lunarclient",
]

def user_config():
    tool = shellApp(
        "niri-session-restore",
        [pkg("python3")],
        concat("exec python3 ", file("session-restore.py", repoText("modules/home-manager/gui/niri/session-restore.py")), ' "$@"\n'),
    )
    config = file("niri-session-restore.json", toJSON({"skip_spawn_apps": _SKIP_SPAWN_APPS}))
    # systemd.user.services にすると、HM の sd-switch が switch のたびに復元を再実行してしまう。
    unit = file("niri-session-restore.service", concat(
        "[Unit]\nDescription=Restore and save the local Niri session\n",
        "After=niri.service\nAfter=kanshi.service\nRequisite=niri.service\nPartOf=niri.service\nConditionEnvironment=NIRI_SOCKET\n",
        "[Service]\nUMask=0077\nExecStart=", tool, "/bin/niri-session-restore --config ", config, " run\n",
    ))
    return {"home": {
        "home.packages": [tool],
        ("xdg", "configFile", "systemd/user/niri-session-restore.service", "source"): unit,
        ("xdg", "configFile", "systemd/user/niri.service.d/30-niri-session-restore.conf", "text"): "[Unit]\nWants=niri-session-restore.service\n",
    }}
