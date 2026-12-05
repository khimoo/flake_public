import QtQuick
import QmlOverlay

// ManagedApp は起動だけを行い、実際に表示されたウィンドウを OverlayShell がカードにする。
// name を持つアプリは、Hub の「オーバーレイ」欄と qml-overlay-ctl toggle-app で起動と終了を切り替えられる。
OverlayShell {
    persistLayout: true

    // Hub ウィンドウが Quickshell として公開する Wayland app_id。
    Component.onCompleted: Overlay.defaultFocusAppId = "org.quickshell"

    // Hub の「オーバーレイ」欄は Hub 自身を表示しないので、name "hub" は RightColumn.qml と揃える。
    ManagedApp { name: "hub"; label: "Hub"; command: ["qs-hub-run", "card.qml"] }
    ManagedApp { name: "twindesk"; label: "TwinDesk"; command: ["twindesk", "--ozone-platform=wayland"] }
    ManagedApp { name: "sticky"; label: "付箋"; command: ["com.vixalien.sticky"] }
    ManagedApp { name: "thunderbird"; label: "Thunderbird"; command: ["thunderbird"] }

    ManagedApp {
        name: "discord"
        label: "Discord"
        command: ["Discord", "--enable-features=UseOzonePlatform", "--ozone-platform=wayland", "--enable-wayland-ime", "--wayland-text-input-version=3"]
    }

    ManagedApp { name: "draft"; label: "下書き"; command: ["draft"] }
    ManagedApp {
        name: "slack"
        label: "Slack"
        command: ["slack", "--ozone-platform=wayland", "--enable-wayland-ime", "--wayland-text-input-version=3"]
    }
    ManagedApp { name: "qml-media-pinboard"; label: "Media Pinboard"; command: ["qml-media-pinboard"] }
}
