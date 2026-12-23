//@ pragma UseQApplication
//@ pragma AppId plamo-paste
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    // What was pasted last: "text", "image", or "" for nothing.
    property string kind
    property string path

    Process {
        id: clipboard
        command: [Quickshell.env("PLAMO_PASTE_READ")]
        stdout: StdioCollector {
            onStreamFinished: {
                const [kind, path] = text.trim().split("\t");
                if (kind === "") {
                    result.note = "クリップボードに文字も画像もありません";
                    return;
                }
                // First, because it takes the old blocks away. An image cannot draw the blocks of a text.
                result.translate(kind, path);
                root.path = path;
                root.kind = kind;
            }
        }
        stderr: SplitParser { onRead: line => console.warn(line) }
    }

    ResultWindow {
        id: result

        implicitWidth: 640
        implicitHeight: 480
        offersBoth: true
        onTargetChanged: {
            if (root.kind !== "")
                translate(root.kind, root.path);
        }
        onPasted: clipboard.running = true

        TranslatedText {
            anchors.fill: parent
            visible: root.kind === "text"
            window: result
        }

        TranslatedImage {
            visible: root.kind === "image"
            source: visible ? "file://" + root.path : ""
            window: result
        }
    }
}
