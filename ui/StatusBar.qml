import QtQuick

// Archy OS status rail: compact diagnostics plus two explicit buttons for
// the notification and control panels.  Nothing here depends on edge gestures.
Item {
    id: bar
    height: 30

    signal ncRequested()
    signal ccRequested()

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.04, 0.04, 0.05, 0.82)
    }
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: Qt.rgba(1, 1, 1, 0.07)
    }

    Row {
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        width: 112

        Icon {
            name: sys.wifiOn ? "wifi" : "signal"
            size: 12
            color: theme.subtext
            opacity: sys.wifiOn ? 1 : 0.55
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: sys.ip
            color: theme.subtext
            font.pixelSize: 10
            width: 90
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
        font.letterSpacing: 0.2
        Accessible.name: "Hora " + text
        Accessible.role: Accessible.StaticText
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Rectangle {
            visible: sys.sshOn
            width: 5
            height: 5
            radius: theme.radius
            color: theme.green
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: sys.sshOn
            text: "SSH"
            color: theme.subtext
            font.pixelSize: 10
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            width: 30
            height: 30

            Rectangle {
                anchors.fill: parent
                anchors.margins: 3
                radius: theme.radius
                color: noticePress.pressed ? theme.high : "transparent"
                border.width: 1
                border.color: theme.border
            }
            Icon {
                anchors.centerIn: parent
                name: "bell"
                size: 14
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
            width: 30
            height: 30

            Rectangle {
                anchors.fill: parent
                anchors.margins: 3
                radius: theme.radius
                color: controlPress.pressed ? theme.high : "transparent"
                border.width: 1
                border.color: theme.border
            }
            Icon {
                anchors.centerIn: parent
                name: "sliders"
                size: 14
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
