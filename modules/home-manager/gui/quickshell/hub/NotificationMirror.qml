import QtQuick
import Quickshell
import Quickshell.Io

// NotificationStore と同じ形で、別プロセスの NotificationBridge が書いた履歴を読み、操作をそちらへ送る。
Item {
    id: mirror

    property bool dnd: false
    property var history: []
    property int unreadCount: 0

    property bool applying: false
    property string lastText: ""
    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/qs-hub-notify"

    function send(message) {
        // 送信が失敗しても、次の読み直しで通知のプロセスの状態に戻す。
        lastText = "";
        Quickshell.execDetached(["qs-hub-notify-ctl", message]);
    }

    function markAllRead() { send("read-all"); }
    function removeEntry(entryId) { send("remove " + entryId); }
    function clearAll() { send("clear"); }
    function invokeDefault(entry) { if (entry) send("invoke " + entry.entryId); }

    onDndChanged: if (!applying) send(dnd ? "dnd on" : "dnd off")

    FileView {
        id: stateFile
        path: mirror.dir + "/state.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            var raw = text();
            if (raw === mirror.lastText) return;
            var s;
            try { s = JSON.parse(raw); } catch (e) { return; }
            mirror.lastText = raw;
            mirror.applying = true;
            mirror.dnd = s.dnd === true;
            mirror.history = s.history || [];
            mirror.unreadCount = s.unreadCount || 0;
            mirror.applying = false;
        }
    }

    // 通知プロセスが後から起動したときと、置き換えで監視が外れたときにも読み直す。
    Timer {
        interval: 2000
        running: true
        repeat: true
        onTriggered: stateFile.reload()
    }
}
