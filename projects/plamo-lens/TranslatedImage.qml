import QtQuick

Image {
    id: picture

    required property ResultWindow window
    // The part of the image to show, in its pixels. Empty for all of it.
    property rect region
    // Pixels of the image for each logical one of the window.
    readonly property real scaling: implicitWidth / Math.max(1, width)

    anchors.centerIn: parent
    width: Math.min(parent.width, parent.height * implicitWidth / Math.max(1, implicitHeight))
    height: width * implicitHeight / Math.max(1, implicitWidth)
    sourceClipRect: region
    smooth: true

    Repeater {
        model: picture.visible ? picture.window.blocks : []
        Rectangle {
            required property var modelData
            required property int index
            readonly property string translation: picture.window.translations[index] ?? ""
            readonly property var box: modelData.box

            x: (box[0] - picture.region.x) / picture.scaling - 2
            y: (box[1] - picture.region.y) / picture.scaling - 1
            width: (box[2] - box[0]) / picture.scaling + 4
            height: Math.max((box[3] - box[1]) / picture.scaling + 2, label.contentHeight)
            visible: translation !== "" && !picture.window.showsOriginal
            color: modelData.background

            Text {
                id: label
                x: 2
                width: parent.width - 4
                height: (parent.box[3] - parent.box[1]) / picture.scaling + 2
                text: parent.translation
                textFormat: Text.PlainText
                color: parent.modelData.color
                wrapMode: Text.Wrap
                fontSizeMode: Text.Fit
                font.pixelSize: Math.max(minimumPixelSize, parent.modelData.lineHeight / picture.scaling * 0.9)
                minimumPixelSize: 12
                lineHeight: 0.9
                // A paragraph grows as its parts arrive. It must not move then.
                verticalAlignment: height > 2 * font.pixelSize || contentHeight > height ? Text.AlignTop : Text.AlignVCenter
            }
        }
    }
}
