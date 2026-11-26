import QtQuick

// iOS 18 alert: centred rounded card with hairline separated actions.
Item {
    id: dialog

    property bool open: false

    signal action(string name)
    signal dismissed()

    visible: opacity > 0.01
    opacity: dialog.open ? 1 : 0

    Behavior on opacity {
        NumberAnimation { duration: 150 }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
        MouseArea {
            anchors.fill: parent
            onClicked: dialog.dismissed()
        }
    }

    Rectangle {
        id: card
        width: 272
        height: content.height
        radius: 22
        anchors.centerIn: parent
        color: Qt.rgba(0.17, 0.17, 0.18, 0.98)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.08)

        Column {
            id: content
            width: parent.width

            Column {
                width: parent.width
                topPadding: 18
                bottomPadding: 14
                spacing: 4

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Opções de energia"
                    color: theme.text
                    font.pixelSize: 15
                    font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: sys.model
                    color: theme.outline
                    font.pixelSize: 10
                }
            }

            Repeater {
                model: [
                    { name: "SHUTDOWN", label: "Desligar", danger: true },
                    { name: "REBOOT", label: "Reiniciar", danger: false },
                    { name: "LOCK", label: "Bloquear tela", danger: false }
                ]

                delegate: Item {
                    width: content.width
                    height: 46

                    Rectangle {
                        anchors.top: parent.top
                        width: parent.width
                        height: 1
                        color: theme.separator
                        opacity: 0.5
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: actionMouse.pressed ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                    }

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: modelData.danger ? theme.red : theme.blue
                        font.pixelSize: 14
                    }

                    MouseArea {
                        id: actionMouse
                        anchors.fill: parent
                        onClicked: dialog.action(modelData.name)
                    }
                }
            }

            Item {
                width: content.width
                height: 46

                Rectangle {
                    anchors.top: parent.top
                    width: parent.width
                    height: 1
                    color: theme.separator
                    opacity: 0.5
                }

                Rectangle {
                    anchors.fill: parent
                    color: cancelMouse.pressed ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                }

                Text {
                    anchors.centerIn: parent
                    text: "Cancelar"
                    color: theme.blue
                    font.pixelSize: 14
                    font.bold: true
                }

                MouseArea {
                    id: cancelMouse
                    anchors.fill: parent
                    onClicked: dialog.dismissed()
                }
            }
        }
    }
}
