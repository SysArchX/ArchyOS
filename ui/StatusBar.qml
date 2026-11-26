import QtQuick

// iOS status bar: 26 px, clock on the left, Wi-Fi + short IP + SSH on the
// right.  There is no battery: a Raspberry Pi has no battery.
Item {
    id: bar
    height: 26

    Text {
        id: clockLabel
        anchors.left: parent.left
        anchors.leftMargin: 24
        anchors.verticalCenter: parent.verticalCenter
        text: sys.clock
        color: theme.text
        font.pixelSize: 12
        font.bold: true
        font.letterSpacing: 0.2
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5

        Icon {
            name: sys.wifiOn ? "wifi" : "signal"
            size: 12
            color: theme.text
            opacity: sys.wifiOn ? 1 : 0.55
            anchors.verticalCenter: parent.verticalCenter
        }

        Row {
            visible: sys.sshOn
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                width: 5
                height: 5
                radius: 2.5
                color: theme.green
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "SSH"
                color: theme.text
                font.pixelSize: 9
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
