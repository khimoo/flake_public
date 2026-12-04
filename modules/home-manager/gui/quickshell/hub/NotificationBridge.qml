import QtQuick
import Quickshell
import Quickshell.Io

// 通知サーバーを持つプロセスの側。オーバーレイの中のハブ（NotificationMirror）に履歴を JSON で渡し、操作をソケットで受ける。
Item {
    id: bridge

    required property var store

    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/qs-hub-notify"

    function snapshot() {
        return JSON.stringify({
            dnd: store.dnd,
            unreadCount: store.unreadCount,
            history: store.history.map(h => ({
                entryId: h.entryId,
                notifId: h.notifId,
                appName: h.appName,
                summary: h.summary,
                body: h.body,
                timeText: h.timeText,
                isCritical: h.isCritical,
                read: h.read
            }))
        });
    }

    function entry(entryId) {
        return store.history.find(h => h.entryId === entryId) || null;
    }

    function handle(message) {
        var parts = message.split(" ");
        var id = Number(parts[1]);
        switch (parts[0]) {
        case "dnd": store.dnd = parts[1] === "on"; break;
        case "read-all": store.markAllRead(); break;
        case "remove": store.removeEntry(id); break;
        case "clear": store.clearAll(); break;
        case "invoke": store.invokeDefault(entry(id)); break;
        default: return false;
        }
        return true;
    }

    FileView {
        id: stateFile
        path: bridge.dir + "/state.json"
        blockLoading: false
        printErrors: false
    }

    Timer {
        id: writeTimer
        interval: 50
        onTriggered: stateFile.setText(bridge.snapshot())
    }

    Connections {
        target: bridge.store
        function onHistoryChanged() { writeTimer.restart(); }
        function onDndChanged() { writeTimer.restart(); }
        function onUnreadCountChanged() { writeTimer.restart(); }
    }

    Component.onCompleted: writeTimer.restart()

    SocketServer {
        path: bridge.dir + "/notify.sock"
        active: true

        handler: Socket {
            id: peer
            property bool handled: false

            parser: SplitParser {
                onRead: message => {
                    if (peer.handled) return;
                    peer.handled = true;
                    peer.write(bridge.handle(message) ? "ok\n" : "invalid\n");
                    peer.flush();
                    peer.connected = false;
                }
            }
        }
    }
}
