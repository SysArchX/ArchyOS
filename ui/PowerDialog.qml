import QtQuick

// Archy OS alert: centred rounded card with hairline separated actions.
// Besides the power menu it doubles as the shared confirmation alert used by
// destructive actions (delete, uninstall, wipe, reboot, shutdown).
Item {
    id: dialog

    property bool open: false
    property string titleText: "Opções de energia"
    property string messageText: ""
    property string confirmLabel: ""
    property string confirmName: ""
    property bool destructive: false

    readonly property int animMs: sys.ecoMode ? 90 : 150

    signal action(string name)
    signal dismissed()

    function accept() {
        dialog.action(confirmName !== "" ? confirmName : "CONFIRM")
        dialog.open = false
    }

    visible: opacity > 0.01
    opacity: dialog.open ? 1 : 0

    Behavior on opacity {
        NumberAnimation { duration: dialog.animMs; easing.type: Easing.OutCubic }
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
        width: Math.min(272, dialog.width - 32)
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
                leftPadding: 14
                rightPadding: 14
                spacing: 6

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 28
                    text: dialog.titleText
                    color: theme.text
                    font.pixelSize: 15
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    Accessible.name: text
                    Accessible.role: Accessible.AlertMessage
                }
                Text {
                    visible: dialog.messageText !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 28
                    text: dialog.messageText
                    color: theme.subtext
                    font.pixelSize: 12
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    Accessible.name: text
                    Accessible.role: Accessible.StaticText
                }
                Text {
                    visible: dialog.confirmLabel === ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: sys.model
                    color: theme.outline
                    font.pixelSize: 11
                    width: card.width - 28
                    elide: Text.ElideRight
                }
            }

            // Confirmation mode: cancel / destructive action side by side.
            Item {
                visible: dialog.confirmLabel !== ""
                width: content.width
                height: visible ? 48 : 0

                Rectangle {
                    x: 0
                    y: 0
                    width: parent.width
                    height: 1
                    color: theme.separator
                    opacity: 0.5
                }
                Rectangle {
                    x: parent.width / 2
                    y: 0
                    width: 1
                    height: parent.height
                    color: theme.separator
                    opacity: 0.5
                }

                Text {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -parent.width / 4
                    text: "Cancelar"
                    color: theme.text
                    font.pixelSize: 13
                }
                MouseArea {
                    width: parent.width / 2
                    height: parent.height
                    onClicked: dialog.dismissed()
                    Accessible.name: "Cancelar"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                    Keys.onReturnPressed: dialog.dismissed()
                }

                Text {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: parent.width / 4
                    text: dialog.confirmLabel
                    color: dialog.destructive ? theme.red : theme.blue
                    font.pixelSize: 13
                    font.bold: true
                }
                MouseArea {
                    x: parent.width / 2
                    width: parent.width / 2
                    height: parent.height
                    onClicked: dialog.accept()
                    Accessible.name: dialog.confirmLabel
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                    Keys.onReturnPressed: dialog.accept()
                }
            }

            // Power menu mode: the original three power choices.
            Repeater {
                model: dialog.confirmLabel === "" ? [
                    { name: "SHUTDOWN", label: "Desligar", danger: true },
                    { name: "REBOOT", label: "Reiniciar", danger: false },
                    { name: "LOCK", label: "Bloquear tela", danger: false }
                ] : []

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
                        Accessible.name: modelData.label
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: true
                        Keys.onReturnPressed: dialog.action(modelData.name)
                    }
                }
            }

            Item {
                visible: dialog.confirmLabel === ""
                width: content.width
                height: visible ? 46 : 0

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
                    Accessible.name: "Cancelar"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                    Keys.onReturnPressed: dialog.dismissed()
                }
            }
        }
    }
}
