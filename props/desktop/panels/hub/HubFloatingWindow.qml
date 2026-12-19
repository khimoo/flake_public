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
        id: content
        anchors.fill: parent
        store: win.store
        hostWindow: win
        embedded: true
        Window.onActiveChanged: content.cardActiveChanged()
        onDismissRequested: Quickshell.execDetached(["niri", "msg", "action", "close-overlay"])
    }
}
