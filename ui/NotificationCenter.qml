import QtQuick

// Archy OS Notification Center: solid graphite surface, square tiles and the
// same six-pixel geometry as every other panel. Opened by Avisos in the rail.
Item {
    id: nc

    property bool open: false
    readonly property int animMs: sys.ecoMode ? 90 : 260

    signal closeRequested()
    signal appRequested(string id)
    signal updateActionRequested(string notifId, string action)

    opacity: nc.open ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: nc.animMs; easing.type: Easing.OutCubic } }

    Rectangle {
        id: panel
        width: parent.width
        height: parent.height + 40
        y: nc.open ? 0 : -height
        radius: theme.radius
        color: theme.surface
        border.width: 1
        border.color: theme.border

        Behavior on y {
            NumberAnimation { duration: nc.animMs; easing.type: Easing.OutCubic }
        }

        MouseArea { anchors.fill: parent }

        Rectangle {
            x: 0
            y: 0
            width: 3
            height: parent.height
            color: theme.primary
            opacity: 0.85
        }

        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.top: parent.top
            anchors.topMargin: 12
            width: 62
            height: 30
            radius: theme.radius
            color: ncClosePress.pressed ? theme.high : theme.container
            border.width: 1
            border.color: theme.border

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
            x: 16
            y: 14
            text: "Avisos"
            color: theme.text
            font.pixelSize: 14
            font.bold: true
        }
        Text {
            x: 16
            y: 38
            text: sys.longDate
            color: theme.subtext
            font.pixelSize: 11
        }

        Text {
            id: bigClock
            x: 16
            y: 56
            text: sys.clock
            color: theme.text
            font.pixelSize: 38
            font.weight: Font.DemiBold
            font.letterSpacing: -1.4
        }

        Rectangle {
            x: 16
            y: 106
            width: parent.width - 32
            height: 30
            radius: theme.radius
            color: theme.container
            border.width: 1
            border.color: theme.border

            Text {
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                text: "Notificações"
                color: theme.text
                font.pixelSize: 12
                font.bold: true
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: sys.notifications.length > 0 ? "Limpar" : "Nenhuma"
                color: sys.notifications.length > 0 ? theme.primary : theme.outline
                font.pixelSize: 11
                font.bold: true

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -12
                    onClicked: sys.clearNotifications()
                    Accessible.name: "Limpar notificações"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: nc.open
                    enabled: sys.notifications.length > 0
                }
            }
        }

        Flickable {
            id: list
            x: 12
            y: 146
            width: parent.width - 24
            height: parent.height - y - 12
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
                        readonly property string notifId: modelData.id
                        readonly property bool isUpdate: modelData.title === "ArchyOS Update"
                        readonly property var actions: (modelData.actions && modelData.actions.length)
                                                       ? modelData.actions : []
                        width: cards.width
                        height: actions.length > 0 ? 108 : 66
                        radius: theme.radius
                        color: theme.container
                        border.width: 1
                        border.color: theme.border

                        Rectangle {
                            x: 0
                            width: 3
                            height: parent.height
                            color: theme.primary
                            opacity: 0.8
                        }

                        Rectangle {
                            id: tile
                            x: 12
                            width: 36
                            height: 36
                            radius: theme.radius
                            anchors.verticalCenter: parent.verticalCenter
                            color: cardPress.pressed ? theme.high : theme.fill

                            Icon {
                                anchors.centerIn: parent
                                name: modelData.icon
                                size: 17
                                color: theme.primary
                            }
                        }

                        Column {
                            x: 58
                            width: parent.width - 100
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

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
                            font.pixelSize: 10
                        }

                        MouseArea {
                            id: cardPress
                            anchors.fill: parent
                            anchors.bottomMargin: card.actions.length > 0 ? 38 : 0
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

                        Row {
                            id: actionRow
                            visible: card.actions.length > 0
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 8
                            spacing: 8
                            z: 2

                            Repeater {
                                model: card.actions

                                delegate: Rectangle {
                                    readonly property string actionId: modelData.id
                                    readonly property string actionLabel: {
                                        if (actionId === "applyUpdate") return "Aplicar"
                                        if (actionId === "dismiss") return "Descartar"
                                        if (actionId === "open" || actionId === "openApp") return "Abrir"
                                        if (actionId === "clear") return "Limpar"
                                        if (actionId === "settings") return "Configurações"
                                        return "Executar"
                                    }
                                    width: Math.max(72, label.implicitWidth + 20)
                                    height: 30
                                    radius: theme.radius
                                    color: actionMouse.pressed ? theme.high : theme.fill
                                    border.width: 1
                                    border.color: theme.border

                                    Text {
                                        id: label
                                        anchors.centerIn: parent
                                        text: actionLabel
                                        color: actionId === "applyUpdate" ? theme.primary : theme.text
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                    MouseArea {
                                        id: actionMouse
                                        anchors.fill: parent
                                        onClicked: {
                                            if (actionId === "applyUpdate" || card.isUpdate)
                                                nc.updateActionRequested(card.notifId, actionId)
                                            else
                                                sys.notificationAction(card.notifId, actionId)
                                        }
                                        Accessible.name: actionLabel
                                        Accessible.role: Accessible.Button
                                        activeFocusOnTab: nc.open
                                        Keys.onReturnPressed: {
                                            if (actionId === "applyUpdate" || card.isUpdate)
                                                nc.updateActionRequested(card.notifId, actionId)
                                            else
                                                sys.notificationAction(card.notifId, actionId)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Item {
                    visible: sys.notifications.length === 0
                    width: cards.width
                    height: 150

                    Column {
                        anchors.centerIn: parent
                        spacing: 8

                        Rectangle {
                            width: 44
                            height: 44
                            radius: theme.radius
                            color: theme.container
                            border.width: 1
                            border.color: theme.border
                            anchors.horizontalCenter: parent.horizontalCenter

                            Icon {
                                anchors.centerIn: parent
                                name: "check"
                                size: 21
                                color: theme.outline
                            }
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
