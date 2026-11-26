import QtQuick

// iOS 18 keyboard key: rounded 6 px, dark grey, white label.
Rectangle {
    id: cap

    property string label: ""
    property string iconName: ""
    property color baseColor: "#3A3A3C"
    property color textColor: "#FFFFFF"
    property real keyWidth: 28
    property real keyHeight: 29
    property int labelSize: label.length > 1 ? 9 : 15

    signal tapped()

    width: keyWidth
    height: keyHeight
    radius: 6
    color: mouse.pressed ? "#6C6C70" : baseColor

    property bool pressed: mouse.pressed

    Text {
        visible: cap.iconName === ""
        anchors.centerIn: parent
        text: cap.label
        color: cap.textColor
        font.pixelSize: cap.labelSize
        font.bold: cap.label.length > 1
    }

    Icon {
        visible: cap.iconName !== ""
        anchors.centerIn: parent
        name: cap.iconName
        size: 15
        color: cap.textColor
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        onClicked: cap.tapped()
    }
}
