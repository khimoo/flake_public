import QtQuick
import QtCore
import QmlOverlay

// packages/twindesk のパッチが書く $XDG_RUNTIME_DIR/twindesk-status.json を読んで、スマホの状態を出す。
// file: の読み込みには QML_XHR_ALLOW_FILE_READ=1 が要る（qml_overlay.star のサービスが設定する）。
DesktopCard {
    id: card

    property var status: null
    readonly property string source: StandardPaths.writableLocation(StandardPaths.RuntimeLocation) + "/twindesk-status.json"

    title: "スマホ"

    function load() {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            try {
                card.status = xhr.responseText ? JSON.parse(xhr.responseText) : null;
            } catch (e) {
                card.status = null;
            }
        };
        xhr.open("GET", source);
        xhr.send();
    }

    function batteryText(s) {
        if (s.battery === null || s.battery === undefined)
            return "";
        return "電池 " + s.battery + "%" + (s.charging ? "（充電中）" : "");
    }

    function mediaText(m) {
        if (!m || !m.title)
            return "";
        return (m.playing ? "▶ " : "❚❚ ") + m.title + (m.artist ? " / " + m.artist : "") + (m.app ? "（" + m.app + "）" : "");
    }

    Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: card.load()
    }

    Column {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 6

        Text {
            width: parent.width
            elide: Text.ElideRight
            font.pixelSize: 18
            font.bold: true
            color: "#e8e8ef"
            text: !card.status ? "TwinDesk が動いていない"
                : card.status.connected ? card.status.name : "未接続"
        }

        Text {
            width: parent.width
            elide: Text.ElideRight
            font.pixelSize: 13
            color: "#a8a8b8"
            visible: text !== ""
            text: card.status && card.status.connected
                ? [card.status.model, card.status.transport === "usb" ? "USB" : "ワイヤレス"].filter(t => t).join(" · ")
                : ""
        }

        Text {
            width: parent.width
            font.pixelSize: 15
            color: "#e8e8ef"
            visible: text !== ""
            text: card.status && card.status.connected ? card.batteryText(card.status) : ""
        }

        Text {
            width: parent.width
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.pixelSize: 13
            color: "#c8c8d8"
            visible: text !== ""
            text: card.status && card.status.connected ? card.mediaText(card.status.media) : ""
        }
    }
}
