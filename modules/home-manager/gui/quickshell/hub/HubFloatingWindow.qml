import QtQuick
import Quickshell

FloatingWindow {
    id: win

    required property var store

    title: "Hub"
    color: Theme.base
    implicitWidth: 880
    implicitHeight: 600

    HubContent {
        anchors.fill: parent
        store: win.store
        hostWindow: win
        embedded: true
        // カードにキーボードフォーカスが戻ったら、検索欄から入力を再開する。
        Window.onActiveChanged: if (Window.active) focusSearch()
        onDismissRequested: Quickshell.execDetached(["qml-overlay-ctl", "hide"])
    }
}
