import QtQuick

// Archy OS status rail: silkscreen diagnostics and two keyed buttons for the
// notification and control panels.  Nothing here depends on edge gestures.
Item {
    id: bar
    height: 30

    signal ncRequested()
    signal ccRequested()

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.031, 0.035, 0.043, 0.86)
    }
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: theme.hairline
        opacity: 0.7
    }

    Row {
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        width: 108

        Icon {
            name: sys.wifiOn ? "wifi" : "signal"
            size: 11
            color: sys.wifiOn ? theme.primary : theme.outline
            opacity: sys.wifiOn ? 1 : 0.6
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: sys.ip
            color: theme.subtext
            font.pixelSize: theme.microSize
            font.letterSpacing: 0.5
            width: 86
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Text {
        id: clockLabel
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        text: sys.clock
        color: theme.text
        font.pixelSize: 12
        font.bold: true
        font.letterSpacing: 0.8
        Accessible.name: "Hora " + text
        Accessible.role: Accessible.StaticText
    }

    Rectangle {
        anchors.horizontalCenter: clockLabel.horizontalCenter
        anchors.top: clockLabel.bottom
        anchors.topMargin: 1
        width: 10
        height: 1
        color: theme.primary
        opacity: 0.8
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 5
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Row {
            visible: sys.sshOn
            spacing: 3
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                width: 4
                height: 4
                color: theme.green
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "SSH"
                color: theme.subtext
                font.pixelSize: theme.microSize
                font.bold: true
                font.letterSpacing: 0.8
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: 28
            height: 28

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: theme.radius
                color: noticePress.pressed ? theme.press : "transparent"
                border.width: 1
                border.color: noticePress.pressed ? theme.primary : "transparent"
            }
            Icon {
                anchors.centerIn: parent
                name: "bell"
                size: 13
                color: noticePress.pressed ? theme.primary : theme.subtext
            }
            MouseArea {
                id: noticePress
                anchors.fill: parent
                onClicked: bar.ncRequested()
                Accessible.name: "Abrir avisos"
                Accessible.role: Accessible.Button
                activeFocusOnTab: true
                Keys.onReturnPressed: bar.ncRequested()
            }
        }

        Item {
            width: 28
            height: 28

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: theme.radius
                color: controlPress.pressed ? theme.press : "transparent"
                border.width: 1
                border.color: controlPress.pressed ? theme.primary : "transparent"
            }
            Icon {
                anchors.centerIn: parent
                name: "sliders"
                size: 13
                color: controlPress.pressed ? theme.primary : theme.subtext
            }
            MouseArea {
                id: controlPress
                anchors.fill: parent
                onClicked: bar.ccRequested()
                Accessible.name: "Abrir controles"
                Accessible.role: Accessible.Button
                activeFocusOnTab: true
                Keys.onReturnPressed: bar.ccRequested()
            }
        }
    }
}
