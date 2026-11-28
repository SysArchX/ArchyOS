import QtQuick

// Archy OS Notification Center, aberto pelo botão Avisos da barra superior.
Item {
    id: nc

    property bool open: false
    readonly property int animMs: sys.ecoMode ? 90 : 260

    // Stay in the visual tree until the exit fade has finished.
    opacity: nc.open ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: nc.animMs; easing.type: Easing.OutCubic } }

    signal closeRequested()
    signal appRequested(string id)

    Rectangle {
        id: panel
        width: parent.width
        height: parent.height + 40
        y: nc.open ? 0 : -height
        radius: 8
        color: theme.curtain
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.06)

        Behavior on y {
            NumberAnimation { duration: nc.animMs; easing.type: Easing.OutCubic }
        }

        MouseArea { anchors.fill: parent }

        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.top: parent.top
            anchors.topMargin: 12
            width: 58
            height: 28
            radius: 5
            color: ncClosePress.pressed ? theme.high : "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)

            Text {
                anchors.centerIn: parent
                text: "Fechar"
                color: theme.primary
                font.pixelSize: 11
                font.bold: true
            }
            MouseArea {
                id: ncClosePress
                anchors.fill: parent
                onClicked: nc.closeRequested()
                Accessible.name: "Fechar avisos"
                Accessible.role: Accessible.Button
                activeFocusOnTab: nc.open
                Keys.onReturnPressed: nc.closeRequested()
            }
        }

        Text {
            id: bigClock
            x: 22
            y: 18
            text: sys.clock
            color: theme.text
            font.pixelSize: 46
            font.weight: Font.Light
            font.letterSpacing: -1.5
        }

        Text {
            x: 24
            y: 70
            text: sys.longDate
            color: theme.subtext
            font.pixelSize: 11
            font.bold: true
        }

        Row {
            x: 22
            y: 94
            width: parent.width - 44

            Text {
                text: "Notificações"
                color: theme.text
                font.pixelSize: 12
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
            }

            Item { width: parent.width - 150; height: 1 }

            Text {
                text: sys.notifications.length > 0 ? "Limpar" : ""
                color: theme.blue
                font.pixelSize: 11
                anchors.verticalCenter: parent.verticalCenter

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -14
                    onClicked: sys.clearNotifications()
                    Accessible.name: "Limpar notificações"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: nc.open
                }
            }
        }

        Flickable {
            id: list
            x: 12
            y: 114
            width: parent.width - 24
            height: 300
            contentWidth: width
            contentHeight: cards.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: cards
                width: parent.width
                spacing: 8

                Repeater {
                    model: sys.notifications

                    delegate: Rectangle {
                        id: card
                        width: cards.width
                        height: 60
                        radius: 6
                        color: Qt.rgba(0.17, 0.17, 0.18, 0.94)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        Rectangle {
                            id: tile
                            x: 10
                            width: 32
                            height: 32
                            radius: 9
                            anchors.verticalCenter: parent.verticalCenter
                            color: theme.blue

                            Icon {
                                anchors.centerIn: parent
                                name: modelData.icon
                                size: 16
                                color: "#FFFFFF"
                            }
                        }

                        Column {
                            x: 52
                            width: parent.width - 96
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1

                            Text {
                                text: modelData.title
                                color: theme.text
                                font.pixelSize: 13
                                font.bold: true
                                elide: Text.ElideRight
                                width: parent.width
                            }
                            Text {
                                text: modelData.body
                                color: theme.subtext
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.top: parent.top
                            anchors.topMargin: 10
                            text: modelData.time
                            color: theme.outline
                            font.pixelSize: 11
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (modelData.app !== "")
                                    nc.appRequested(modelData.app)
                            }
                            Accessible.name: modelData.title + ": " + modelData.body
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: nc.open
                            Keys.onReturnPressed: {
                                if (modelData.app !== "")
                                    nc.appRequested(modelData.app)
                            }
                        }
                    }
                }

                Item {
                    visible: sys.notifications.length === 0
                    width: cards.width
                    height: 140

                    Column {
                        anchors.centerIn: parent
                        spacing: 6

                        Icon {
                            name: "check"
                            size: 26
                            color: theme.outline
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                        Text {
                            text: "Sem notificações"
                            color: theme.outline
                            font.pixelSize: 11
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    }
                }
            }
        }

    }
}
