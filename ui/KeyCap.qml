import QtQuick

// Archy OS keyboard key: six-pixel graphite cap, white label.  The visual cap
// stays compact while the touch surface can grow to the 44 px guideline.
Rectangle {
    id: cap

    property string label: ""
    property string iconName: ""
    property color baseColor: theme.fill
    property color textColor: theme.text
    property real keyWidth: 28
    property real keyHeight: 29
    property int labelSize: label.length > 1 ? 10 : 15
    property int touchMargin: 0

    signal tapped()

    width: keyWidth
    height: keyHeight
    radius: theme.radius
    border.width: 1
    border.color: theme.border
    color: mouse.pressed ? theme.high : baseColor

    property bool pressed: mouse.pressed

    Text {
        visible: cap.iconName === ""
        anchors.centerIn: parent
        text: cap.label
        color: cap.textColor
        font.pixelSize: Math.max(10, cap.labelSize)
        font.bold: cap.label.length > 1
        elide: Text.ElideNone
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
        anchors.topMargin: -cap.touchMargin
        anchors.bottomMargin: -cap.touchMargin
        onClicked: cap.tapped()
        Accessible.name: cap.iconName !== "" ? cap.iconName : cap.label
        Accessible.role: Accessible.Button
        activeFocusOnTab: true
        Keys.onReturnPressed: cap.tapped()
    }
}
