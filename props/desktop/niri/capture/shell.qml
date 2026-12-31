import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // selecting → capturing            → 終了
    //           → recording → stopping → 終了
    property string phase: "selecting"

    property string recordingOutput: ""
    property int seconds: 0
    property string mode: "shot"
    property bool systemAudio: false
    property bool microphone: false
    readonly property string audio: systemAudio ? (microphone ? "both" : "system") : (microphone ? "mic" : "none")

    property string pointerOutput: ""
    readonly property string activeOutput: pointerOutput
        || (workspaces.reply?.find(w => w.is_focused)?.output ?? Quickshell.screens[0]?.name ?? "")

    function toggle() {
        if (phase === "selecting" || hideDelay.running) {
            Qt.quit();
        } else if (phase === "recording") {
            phase = "stopping";
            backend.signal(2);
        }
    }

    function submit(output, geometry, windowId) {
        if (phase !== "selecting")
            return;
        const video = mode === "video";
        backend.command = ["capture-backend", mode, output, geometry, windowId, video ? audio : "none"];
        recordingOutput = output;
        phase = video ? "recording" : "capturing";
        hideDelay.start();
    }

    // 手前にあるものから順に並べる。タブ表示の列では全部のタブが同じ位置を返すので、
    // 最後にフォーカスしたものを見えているタブとみなす。
    function windowsOn(output) {
        const overlayOpen = overlayState.reply?.open ?? false;
        const workspace = workspaces.reply?.find(w => w.is_active && w.output === output)?.id;
        const focusedAt = w => w.focus_timestamp ? w.focus_timestamp.secs + w.focus_timestamp.nanos / 1e9 : 0;
        return (windows.reply ?? [])
            .filter(w => w.layout.tile_pos_in_workspace_view
                && (overlayOpen ? w.overlay_output === output : w.workspace_id === workspace))
            .sort((a, b) => b.is_floating - a.is_floating || focusedAt(b) - focusedAt(a));
    }

    IpcHandler {
        target: "capture"
        function toggle(): void { root.toggle(); }
    }

    Process {
        id: backend
        stdout: SplitParser { onRead: line => { if (line === "recording") clock.start(); } }
        stderr: SplitParser { onRead: line => console.warn(line) }
        // exited は、コマンドを起動できなかったときには届かない。
        onRunningChanged: if (!running) Qt.quit()
    }

    // 選択画面の消えたフレームが表示されたことを、コンポジタは知らせてくれない。
    Timer {
        id: hideDelay
        interval: 120
        onTriggered: backend.running = true
    }

    Timer {
        id: clock
        interval: 1000
        repeat: true
        onTriggered: root.seconds++
    }

    PanelWindow {
        visible: backend.running && root.mode === "video"
        screen: Quickshell.screens.find(s => s.name === root.recordingOutput) ?? Quickshell.screens[0]
        anchors { top: true; right: true }
        margins { top: 12; right: 12 }
        implicitWidth: status.implicitWidth + 28
        implicitHeight: 36
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "capture-status"
        Rectangle {
            anchors.fill: parent
            color: "#ed181825"
            radius: 10
            Text {
                id: status
                anchors.centerIn: parent
                color: "#f38ba8"
                font.pixelSize: 14
                text: root.phase === "stopping" ? "保存中…" : !clock.running ? "録画準備中…"
                    : "● " + Math.floor(root.seconds / 60) + ":" + String(root.seconds % 60).padStart(2, "0") + "　停止"
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggle()
            }
        }
    }

    component NiriQuery: Process {
        id: query
        required property string request
        property var reply: null
        command: ["niri", "msg", "-j", request]
        running: true
        stdout: StdioCollector {
            onStreamFinished: if (text) query.reply = JSON.parse(text)
        }
    }

    NiriQuery { id: windows; request: "windows" }
    NiriQuery { id: workspaces; request: "workspaces" }
    NiriQuery { id: overlayState; request: "overlay-state" }

    // 選択中も Niri のキー操作は効くので、ウィンドウの位置を読み直す。
    Process {
        command: ["niri", "msg", "-j", "event-stream"]
        running: root.phase === "selecting"
        stdout: SplitParser { onRead: refresh.start() }
    }

    Timer {
        id: refresh
        interval: 50
        onTriggered: windows.running = workspaces.running = overlayState.running = true
    }

    component Tool: Rectangle {
        id: tool
        required property string icon
        required property string label
        property bool checked: false
        property color accent: "#a3c8ff"
        signal clicked()
        width: 54
        height: 54
        radius: 10
        color: checked ? Qt.alpha(accent, 0.16) : hit.containsMouse ? "#383940" : "transparent"
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: clicked()

        Shape {
            width: 24
            height: 24
            anchors { top: parent.top; topMargin: 6; horizontalCenter: parent.horizontalCenter }
            ShapePath {
                strokeColor: tool.checked ? tool.accent : "#eff0f4"
                strokeWidth: 1.7
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: tool.icon }
            }
        }
        Text {
            anchors { bottom: parent.bottom; bottomMargin: 5; horizontalCenter: parent.horizontalCenter }
            color: tool.checked ? tool.accent : "#d3d4da"
            font.pixelSize: 11
            text: tool.label
        }
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tool.clicked()
        }
    }

    component Divider: Item {
        width: 14
        height: 54
        Rectangle { anchors.centerIn: parent; width: 1; height: 30; color: "#45464c" }
    }

    component Shade: Rectangle { color: "#73000000" }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: overlay
            required property var modelData

            property var dragArea: null
            readonly property var niriWindows: root.windowsOn(modelData.name)
            readonly property var hovered: pointer.containsMouse && !dragArea ? windowAt(pointer.mouseX, pointer.mouseY) : null
            readonly property var target: dragArea ?? (hovered ? windowArea(hovered) : null)
            readonly property rect hole: target ?? Qt.rect(0, 0, 0, 0)

            // 画面の外にはみ出た部分を切り落とし、整数の座標にそろえる。
            function area(x1, y1, x2, y2) {
                const clip = (v, max) => Math.round(Math.max(0, Math.min(v, max)));
                const left = clip(Math.min(x1, x2), width);
                const top = clip(Math.min(y1, y2), height);
                return Qt.rect(left, top, clip(Math.max(x1, x2), width) - left, clip(Math.max(y1, y2), height) - top);
            }

            function windowArea(w) {
                const x = w.layout.tile_pos_in_workspace_view[0] + w.layout.window_offset_in_tile[0];
                const y = w.layout.tile_pos_in_workspace_view[1] + w.layout.window_offset_in_tile[1];
                return area(x, y, x + w.layout.window_size[0], y + w.layout.window_size[1]);
            }

            function windowAt(x, y) {
                return niriWindows.find(w => {
                    const a = windowArea(w);
                    return x >= a.x && x < a.x + a.width && y >= a.y && y < a.y + a.height;
                }) ?? null;
            }

            function submitArea(a, windowId) {
                root.submit(modelData.name, `${modelData.x + a.x},${modelData.y + a.y} ${a.width}x${a.height}`, windowId);
            }

            screen: modelData
            visible: root.phase === "selecting"
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "capture"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            Item {
                focus: true
                Keys.onEscapePressed: Qt.quit()
                Keys.onReturnPressed: root.submit(root.activeOutput, "full", "-")
                Keys.onEnterPressed: root.submit(root.activeOutput, "full", "-")
            }

            Shade { width: parent.width; height: overlay.hole.y }
            Shade { y: overlay.hole.y + overlay.hole.height; width: parent.width; height: parent.height - y }
            Shade { y: overlay.hole.y; width: overlay.hole.x; height: overlay.hole.height }
            Shade { x: overlay.hole.x + overlay.hole.width; y: overlay.hole.y; width: parent.width - x; height: overlay.hole.height }

            Rectangle {
                visible: overlay.target !== null
                x: overlay.hole.x
                y: overlay.hole.y
                width: overlay.hole.width
                height: overlay.hole.height
                color: "transparent"
                border { color: "#89b4fa"; width: 2 }
            }

            MouseArea {
                id: pointer
                property point origin
                readonly property int threshold: 6

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.CrossCursor

                onEntered: root.pointerOutput = overlay.modelData.name
                onPressed: mouse => origin = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    if (pressed && (overlay.dragArea || Math.hypot(mouse.x - origin.x, mouse.y - origin.y) >= threshold))
                        overlay.dragArea = overlay.area(origin.x, origin.y, mouse.x, mouse.y);
                }
                onCanceled: overlay.dragArea = null
                onReleased: mouse => {
                    const a = overlay.dragArea;
                    if (!a) {
                        const w = overlay.windowAt(mouse.x, mouse.y);
                        if (w)
                            overlay.submitArea(overlay.windowArea(w), String(w.id));
                    } else if (a.width >= threshold && a.height >= threshold) {
                        overlay.submitArea(a, "-");
                    } else {
                        overlay.dragArea = null;
                    }
                }
            }

            Rectangle {
                visible: overlay.target !== null
                x: Math.max(0, Math.min(overlay.hole.x, parent.width - width))
                y: overlay.hole.y >= height + 6 ? overlay.hole.y - height - 6 : overlay.hole.y + 6
                width: caption.width + 16
                height: caption.height + 8
                radius: 6
                color: "#ee1e1e2e"

                Text {
                    id: caption
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, 560)
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                    color: "#cdd6f4"
                    font { family: "IBM Plex Sans JP"; pixelSize: 13 }
                    text: {
                        const size = `${overlay.hole.width} × ${overlay.hole.height}`;
                        if (!overlay.hovered)
                            return size;
                        const name = overlay.hovered.title || overlay.hovered.app_id || "ウィンドウ";
                        return name + "　" + size;
                    }
                }
            }

            Rectangle {
                visible: root.activeOutput === overlay.modelData.name && !overlay.dragArea
                anchors { bottom: parent.bottom; bottomMargin: 32; horizontalCenter: parent.horizontalCenter }
                width: bar.width + 14
                height: bar.height + 14
                radius: 16
                color: "#fa1e1f24"
                border.color: "#4c4d53"

                MouseArea { anchors.fill: parent; hoverEnabled: true }
                Row {
                    id: bar
                    anchors.centerIn: parent
                    spacing: 2
                    Tool {
                        label: "撮影"
                        icon: "M5 6H7L9 3H15L17 6H20Q22 6 22 8V18Q22 20 20 20H4Q2 20 2 18V8Q2 6 5 6Z M16 13A4 4 0 1 1 8 13A4 4 0 1 1 16 13Z"
                        checked: root.mode === "shot"
                        onClicked: root.mode = "shot"
                    }
                    Tool {
                        label: "編集"
                        icon: "M4 15L16 3Q17 2 18 3L21 6Q22 7 21 8L9 20L3 21Z M14 5L19 10 M13 21H21"
                        checked: root.mode === "edit"
                        onClicked: root.mode = "edit"
                    }
                    Tool {
                        label: "録画"
                        icon: "M4 5H14Q16 5 16 7V17Q16 19 14 19H4Q2 19 2 17V7Q2 5 4 5Z M16 10L22 6V18L16 14"
                        accent: "#ff969b"
                        checked: root.mode === "video"
                        onClicked: root.mode = "video"
                    }
                    Divider {}
                    Tool {
                        visible: root.mode === "video"
                        label: "PC 音"
                        icon: "M3 9H7L12 5V19L7 15H3Z " + (checked ? "M16 8Q20 12 16 16M19 5Q26 12 19 19" : "M16 10L21 15M16 15L21 10")
                        checked: root.systemAudio
                        onClicked: root.systemAudio = !root.systemAudio
                    }
                    Tool {
                        visible: root.mode === "video"
                        label: "マイク"
                        icon: "M9 6A3 3 0 0 1 15 6V11A3 3 0 0 1 9 11Z M5 10A7 7 0 0 0 19 10M12 17V21M9 21H15" + (checked ? "" : " M3 3L21 21")
                        checked: root.microphone
                        onClicked: root.microphone = !root.microphone
                    }
                    Divider { visible: root.mode === "video" }
                    Tool {
                        label: "全画面"
                        icon: "M4 4H20Q22 4 22 6V16Q22 18 20 18H4Q2 18 2 16V6Q2 4 4 4Z M12 18V21M8 21H16"
                        onClicked: root.submit(overlay.modelData.name, "full", "-")
                    }
                    Tool {
                        label: "Esc"
                        icon: "M6 6L18 18M6 18L18 6"
                        onClicked: Qt.quit()
                    }
                }
            }
        }
    }
}
