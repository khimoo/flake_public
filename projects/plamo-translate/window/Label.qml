import QtQuick

Rectangle {
    property alias text: content.text
    property alias pressed: pointer.pressed
    signal clicked

    width: content.implicitWidth + 20
    height: content.implicitHeight + 10
    radius: 6
    color: "#f0313244"
    Text {
        id: content
        anchors.centerIn: parent
        color: "#cdd6f4"
        font.pixelSize: 13
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        onClicked: parent.clicked()
    }
}
