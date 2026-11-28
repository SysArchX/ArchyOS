import QtQuick

// iOS status bar: 26 px with a centred clock.  The Raspberry Pi has no
// battery, so the secondary slots carry the useful diagnostics instead:
// Wi-Fi/IP on the left, SSH on the right.
Item {
    id: bar
    height: 26

    Text {
        id: clockLabel
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        text: sys.clock
        color: theme.text
        font.pixelSize: 13
        font.bold: true
        font.letterSpacing: 0.2
        Accessible.name: "Hora " + text
        Accessible.role: Accessible.StaticText
    }

    Row {
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        width: 104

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
            font.pixelSize: 11
            width: 85
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Rectangle {
            visible: sys.sshOn
            width: 5
            height: 5
            radius: 2.5
            color: theme.green
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: sys.sshOn
            text: "SSH"
            color: theme.subtext
            font.pixelSize: 11
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
        }
        Icon {
            visible: sys.wifiScanning
            name: "refresh"
            size: 11
            color: theme.blue
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
