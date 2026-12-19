import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: win

    required property var store

    function openHub() { content.openHub(); }
    function closeHub() { content.closeHub(); }
    function toggleHub() { content.toggleHub(); }

    visible: content.hubOpen
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-hub"
    WlrLayershell.keyboardFocus: content.hubOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    HubContent {
        id: content
        anchors.fill: parent
        store: win.store
        hostWindow: win
    }
}
