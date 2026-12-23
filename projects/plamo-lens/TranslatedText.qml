import QtQuick
import QtQuick.Controls

Flickable {
    id: view

    required property ResultWindow window

    contentHeight: edit.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar {}

    TextEdit {
        id: edit
        width: view.width
        padding: 16
        // Space for the labels at the bottom.
        bottomPadding: 40
        text: !view.visible ? "" : view.window.blocks.map((block, index) =>
            (view.window.showsOriginal ? undefined : view.window.translations[index]) ?? block.original).join("")
        textFormat: TextEdit.PlainText
        wrapMode: TextEdit.Wrap
        readOnly: true
        selectByMouse: true
        color: "#cdd6f4"
        selectionColor: "#585b70"
        selectedTextColor: color
        font.pixelSize: 15
    }
}
