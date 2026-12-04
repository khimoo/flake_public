import QtQuick
import QmlOverlay

// 位置と大きさは初期値。動かした後の値は ~/.local/state/qml-overlay-compositor/layout.json に残り、
// `qml-overlay-ctl reset-layout` でここの値に戻る。
OverlayShell {
    persistLayout: true

    ManagedApp {
        cardId: "hub"
        command: ["qs-hub-run", "card.qml"]
        x: 40; y: 40; width: 900; height: 620
    }

    TwinDeskCard {
        cardId: "twindesk"
        x: 960; y: 40; width: 300; height: 200
    }

    // sticky-notes、Thunderbird、Discord は単一インスタンスのアプリなので、外側の Niri では起動しない
    // （qml_overlay.star が gui_apps の autostart と nirinit の復元から外す）。
    ManagedApp {
        cardId: "sticky-notes"
        command: ["com.vixalien.sticky"]
        appId: "com.vixalien.sticky"
        x: 1280; y: 40; width: 600; height: 200
    }

    ManagedApp {
        cardId: "thunderbird"
        command: ["thunderbird"]
        appId: "thunderbird"
        x: 40; y: 680; width: 900; height: 360
    }

    ManagedApp {
        cardId: "discord"
        command: ["Discord", "--enable-features=UseOzonePlatform", "--ozone-platform=wayland", "--enable-wayland-ime", "--wayland-text-input-version=3"]
        appId: "discord"
        x: 960; y: 260; width: 920; height: 440
    }

    ManagedApp {
        cardId: "draft"
        command: ["sh", "-c", "dir=\"${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor\"; mkdir -p \"$dir\"; exec kitty nvim \"$dir/draft.md\""]
        x: 960; y: 720; width: 920; height: 320
    }
}
