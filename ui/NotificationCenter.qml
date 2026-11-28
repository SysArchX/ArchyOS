import QtQuick

// iOS 18 Notification Center, pulled from the top left corner.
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
        radius: 38
        color: theme.curtain
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.06)

        Behavior on y {
            NumberAnimation { duration: nc.animMs; easing.type: Easing.OutCubic }
        }

        MouseArea { anchors.fill: parent }

        Rectangle {
            width: 38
            height: 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.30)
            anchors.horizontalCenter: parent.horizontalCenter
            y: 8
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
                        radius: 18
                        color: Qt.rgba(0.17, 0.17, 0.18, 0.94)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)
                        property real dragX: 0
                        x: dragX
                        opacity: 1 - Math.min(0.6, Math.abs(dragX) / 220)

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
                            property real startX: 0
                            property bool moved: false

                            onPressed: (mouse) => {
                                startX = mouse.x
                                moved = false
                            }
                            onPositionChanged: (mouse) => {
                                var dx = mouse.x - startX
                                if (Math.abs(dx) > 4) {
                                    moved = true
                                    card.dragX = dx
                                }
                            }
                            onReleased: (mouse) => {
                                if (Math.abs(card.dragX) > 70) {
                                    sys.dismissNotification(modelData.id)
                                } else if (!moved) {
                                    if (modelData.app !== "")
                                        nc.appRequested(modelData.app)
                                }
                                card.dragX = 0
                            }
                            onCanceled: card.dragX = 0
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

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 432
            text: "Deslize para cima ou toque aqui para fechar"
            color: theme.subtext
            font.pixelSize: 11
        }

        // Without this the notification center had no way out: the panel
        // covers the whole screen and the background MouseArea is inert.
        MouseArea {
            id: swipeClose
            x: 0
            y: 428
            width: parent.width
            height: parent.height - 428
            property real startY: 0

            onPressed: (mouse) => startY = mouse.y
            onReleased: (mouse) => {
                if (startY - mouse.y > 12 || Math.abs(mouse.y - startY) < 4)
                    nc.closeRequested()
            }
        }
    }
}
