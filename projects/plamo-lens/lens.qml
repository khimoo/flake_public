//@ pragma UseQApplication
//@ pragma AppId plamo-lens
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property string imagePath: "file://" + Quickshell.env("PLAMO_LENS_IMAGE")
    // The selected part of the screenshot in physical pixels.
    property rect region
    property bool selecting: true

    function select(selected) {
        region = selected;
        selecting = false;
        // The next selection can start while this region is still in translation.
        Quickshell.execDetached(["flock", "--unlock", Quickshell.env("PLAMO_LENS_LOCK_FD")]);
        result.backend?.write(JSON.stringify({ x: region.x, y: region.y, width: region.width, height: region.height }) + "\n");
    }

    PanelWindow {
        id: selection

        // The screenshot has physical pixels. The window has logical ones.
        readonly property real scaling: screenshot.implicitWidth / Math.max(1, width)

        visible: root.selecting
        screen: Quickshell.screens.find(screen => screen.name === Quickshell.env("PLAMO_LENS_OUTPUT")) ?? null
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "plamo-lens"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Image {
            id: screenshot
            anchors.fill: parent
            source: root.imagePath
        }

        // Everything outside the area is dark. Four rectangles would leave lines between them at a fractional scale.
        Rectangle {
            x: area.x - border.width
            y: area.y - border.width
            width: area.width + 2 * border.width
            height: area.height + 2 * border.width
            color: "transparent"
            border { width: Math.max(selection.width, selection.height); color: "#66000000" }
        }

        Rectangle {
            id: area
            color: "transparent"
            border { width: 1; color: "#89b4fa" }
        }

        MouseArea {
            property point start
            anchors.fill: parent
            focus: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.CrossCursor
            Keys.onEscapePressed: Qt.quit()

            onPressed: mouse => {
                if (mouse.button === Qt.RightButton)
                    Qt.quit();
                start = Qt.point(mouse.x, mouse.y);
            }
            onPositionChanged: mouse => {
                area.x = Math.min(start.x, mouse.x);
                area.y = Math.min(start.y, mouse.y);
                area.width = Math.abs(mouse.x - start.x);
                area.height = Math.abs(mouse.y - start.y);
            }
            onReleased: {
                if (area.width > 8 && area.height > 8) {
                    // The size of the area on the screen, or less if the window would not fit there.
                    const fit = Math.min(1, 0.9 * selection.width / area.width, 0.9 * selection.height / area.height);
                    result.implicitWidth = Math.max(result.minimumSize.width, area.width * fit);
                    result.implicitHeight = Math.max(result.minimumSize.height, area.height * fit);
                    const scaling = selection.scaling;
                    root.select(Qt.rect(area.x * scaling, area.y * scaling, area.width * scaling, area.height * scaling));
                }
            }
        }
    }

    ResultWindow {
        id: result

        visible: !root.selecting
        // Before the selection, so that the server and the reader start meanwhile.
        Component.onCompleted: translate("screen", Quickshell.env("PLAMO_LENS_IMAGE"))

        TranslatedImage {
            window: result
            source: root.selecting ? "" : root.imagePath
            region: root.region
        }
    }
}
