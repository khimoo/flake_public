import QtQuick
import Quickshell
import Quickshell.Io

// Runs the backend and holds what it reports. The children draw it.
FloatingWindow {
    id: win

    property Process backend: null
    property var blocks: []
    property var translations: ({})
    property string note
    readonly property bool showsOriginal: original.pressed || keys.held && keys.Window.active
    // The language of the translation. A window that offers both shows a button for it.
    property string target: "ja"
    property bool offersBoth: false
    default property alias content: body.data
    signal pasted

    function translate(source, path) {
        cancel();
        blocks = [];
        translations = {};
        note = source === "text" ? "" : "読み取り中…";
        backend = job.createObject(win, { command: [Quickshell.env("PLAMO_LENS_BACKEND"), target, source, path] });
        // The text that had the focus can be gone.
        keys.forceActiveFocus();
    }

    function cancel() {
        const old = backend;
        backend = null;
        old?.signal(15);
    }

    function receive(message) {
        if (message.blocks !== undefined)
            blocks = message.blocks;
        else if (message.note !== undefined)
            note = message.note;
        else
            translations = Object.assign({}, translations, { [message.index]: message.text });
    }

    title: "PLaMo 翻訳"
    minimumSize: Qt.size(320, 80)
    color: "#181825"
    onClosed: Qt.quit()

    Component {
        id: job
        Process {
            id: process
            running: true
            stdinEnabled: true
            stdout: SplitParser {
                onRead: line => {
                    if (win.backend === process)
                        win.receive(JSON.parse(line));
                }
            }
            stderr: SplitParser { onRead: line => console.warn(line) }
            onExited: exitCode => {
                if (win.backend === process) {
                    win.backend = null;
                    if (exitCode !== 0)
                        win.note = "翻訳のプログラムが止まりました";
                }
                process.destroy();
            }
        }
    }

    Item {
        id: keys

        property bool held: false

        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Space)
                held = true;
            else if (event.matches(StandardKey.Paste))
                win.pasted();
        }
        Keys.onReleased: event => {
            if (event.key === Qt.Key_Space && !event.isAutoRepeat)
                held = false;
        }
        // The release goes to another window if the focus moves while the key is down.
        Window.onActiveChanged: held = false

        HoverHandler { id: hover }

        Item {
            id: body
            anchors.fill: parent
        }

        // These lie on the content, so they show only when they are of use.
        Label {
            anchors { left: parent.left; bottom: parent.bottom; margins: 6 }
            visible: win.note !== "" && !win.showsOriginal
            text: win.note
        }

        Row {
            anchors { right: parent.right; bottom: parent.bottom; margins: 6 }
            spacing: 6
            visible: hover.hovered || original.pressed

            Label {
                id: original
                visible: Object.keys(win.translations).length > 0
                text: "原文"
            }

            Label {
                visible: win.offersBoth
                text: win.target === "ja" ? "英→日" : "日→英"
                onClicked: win.target = win.target === "ja" ? "en" : "ja"
            }
        }
    }
}
