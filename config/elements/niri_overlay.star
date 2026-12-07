# 道具: キー 1 回で開閉する Niri のオーバーレイ（khimoo/niri の overlay ブランチ）。
# モニターごとに通常のワークスペースとは別の横スクロールの列を持ち、Quickshell ハブ、Thunderbird、Discord、Slack、
# 下書き、TwinDesk、Media Pinboard のウィンドウを置く（docs/howtouse/overlay.md）。
# 通知は同じハブのプロセスが受け、オーバーレイを閉じていても右上にポップアップを出す。
# 全画面の layer-shell のハブ（quickshell_hub）に戻すときは、desktop.star の niri_overlay を quickshell_hub に替える。
requires = ["quickshell_hub_base", "niri_config", "gui_apps", "ng", "twindesk", "slack"]
needs = ["nixos_system"]

_DRAFT_DIR = "modules/home-manager/gui/draft"

_STARTUP = [
    ["twindesk", "--ozone-platform=wayland"],
    ["thunderbird"],
    ["Discord", "--enable-features=UseOzonePlatform", "--ozone-platform=wayland", "--enable-wayland-ime", "--wayland-text-input-version=3"],
    ["draft"],
    ["slack", "--ozone-platform=wayland", "--enable-wayland-ime", "--wayland-text-input-version=3"],
    ["qml-media-pinboard", "--text-editor", "ng-pin-edit %f"],
]

# (match の条件, 追加の設定)。どのウィンドウも、画面共有中に Vault・クリップボード履歴・メールが映り込まないよう隠す。
_WINDOWS = [
    ('app-id=r#"^org\\.quickshell$"# title=r#"^Hub$"#', ["default-column-width { fixed 880; }"]),
    ('app-id=r#"(?i)^twindesk$"#', []),
    ('app-id=r#"(?i)^(org\\.mozilla\\.)?thunderbird$"#', []),
    ('app-id=r#"(?i)^discord$"#', []),
    ('app-id=r#"(?i)^slack$"#', []),
    ('app-id=r#"^draft$"#', []),
    ('app-id=r#"^qml-media-pinboard$"#', ["draw-border-with-background false"]),
    # Media Pinboard から開く付箋の編集画面。通常のワークスペースに出すと、開いた瞬間にオーバーレイが閉じる。
    ('app-id=r#"^ng-pin-edit$"#', ["open-floating true"]),
]

def _window_rule(match, extra):
    nodes = ["match " + match, "open-in-overlay true", 'block-out-from "screencast"'] + extra
    return "window-rule {\n" + "".join(["    " + node + "\n" for node in nodes]) + "}"

def config(quickshell_hub_base):
    return {"nixos": {
        "environment.systemPackages": [inputPkg("qml-media-pinboard", "default")],
        "systemd.user.services.quickshell-overlay-hub": {
            "description": "Quickshell hub and notifications in the Niri overlay",
            "wantedBy": ["graphical-session.target"],
            "partOf": ["graphical-session.target"],
            "after": ["graphical-session.target"],
            # ハブから開くアプリはセッション本来の PATH（per-user パッケージを含む）から探す。
            "enableDefaultPath": False,
            "unitConfig": {"ConditionEnvironment": "WAYLAND_DISPLAY"},
            "serviceConfig": {
                "ExecStart": concat(quickshell_hub_base.run, "/bin/qs-hub-run overlay.qml"),
                "Restart": "on-failure",
                "RestartSec": 2,
            },
        },
    }}

def user_config(ng):
    draft = shellAppEnv(
        "draft",
        [ng.package],
        {"draft_lua": file("draft.lua", repoText(_DRAFT_DIR + "/draft.lua"))},
        repoText(_DRAFT_DIR + "/draft.sh"),
    )
    pin_edit = shellApp(
        "ng-pin-edit",
        [ng.package],
        repoText(_DRAFT_DIR + "/ng-pin-edit.sh"),
    )
    return {"home": {
        "home.packages": [draft, pin_edit],
    }}

def writes(niri_config, gui_apps):
    return [
        write(
            niri_config,
            overlay = ['default-focus-app-id "org.quickshell"'],
            binds = [
                "Mod pass-through=false { release { toggle-overlay; }; }",
                "Mod+D { toggle-overlay; }",
                "Mod+Shift+D { toggle-window-overlay; }",
            ],
            # recent-windows { binds { ... } } を書くと Niri の既定バインド（Alt+Tab 等）が消えるため、
            # 通常ワークスペース用の Alt+Tab / Alt+grave も明示して残す。
            recent_windows_binds = [
                "Alt+Tab { next-window; }",
                "Alt+Shift+Tab { previous-window; }",
                'Alt+grave { next-window filter="app-id"; }',
                'Alt+Shift+grave { previous-window filter="app-id"; }',
                'Mod+Tab { next-window scope="overlay"; }',
                'Mod+Shift+Tab { previous-window scope="overlay"; }',
                'Mod+grave { next-window scope="overlay" filter="app-id"; }',
                'Mod+Shift+grave { previous-window scope="overlay" filter="app-id"; }',
            ],
            startup = _STARTUP,
            window_rules = [_window_rule(match, extra) for match, extra in _WINDOWS],
        ),
        write(gui_apps, launched_elsewhere = ["thunderbird", "discord", "twindesk-tray"]),
    ]
