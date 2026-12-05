import QtQuick
import QmlOverlay

// ManagedApp は起動だけを行い、実際に表示されたウィンドウを OverlayShell がカードにする。
OverlayShell {
    persistLayout: true

    // Hub ウィンドウが Quickshell として公開する Wayland app_id。
    Component.onCompleted: Overlay.defaultFocusAppId = "org.quickshell"

    ManagedApp { command: ["qs-hub-run", "card.qml"] }
    ManagedApp { command: ["twindesk", "--ozone-platform=wayland"] }
    ManagedApp { command: ["com.vixalien.sticky"] }
    ManagedApp { command: ["thunderbird"] }

    ManagedApp {
        command: ["Discord", "--enable-features=UseOzonePlatform", "--ozone-platform=wayland", "--enable-wayland-ime", "--wayland-text-input-version=3"]
    }

    ManagedApp {
        // 既存のオーバーレイの下書きファイルを開く。
        command: ["sh", "-c", "dir=\"${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor\"; mkdir -p \"$dir\" && exec ng -f --geometry 90x28 -- --cmd 'set title titlestring=ng-draft' \"$dir/draft.md\""]
        // SDL3 ではこの変数が、本体の設定する SDL_VIDEODRIVER より優先される。
        environment: ({ SDL_VIDEO_DRIVER: "wayland", SDL_APP_ID: "ng-draft" })
    }
}
