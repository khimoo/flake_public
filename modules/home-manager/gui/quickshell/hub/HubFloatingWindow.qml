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
        onDismissRequested: Quickshell.execDetached(["qml-overlay-ctl", "hide"])
    }
}
