import QtQuick

// iOS 18 switch, 44x26 with the round knob and springy travel.
Item {
    id: sw

    property bool checked: false

    signal toggled()

    width: 44
    height: 26

    Rectangle {
        anchors.fill: parent
        radius: 13
        color: sw.checked ? theme.green : theme.fill

        Behavior on color {
            ColorAnimation { duration: 150 }
        }
    }

    Rectangle {
        width: 22
        height: 22
        radius: 11
        y: 2
        x: sw.checked ? parent.width - 24 : 2
        color: "#FFFFFF"

        Behavior on x {
            NumberAnimation { duration: 190; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.margins: -6
        onClicked: sw.toggled()
    }
}
