import QtQuick

// Lightweight estilo Archy OS modal used by the security, restore and history flows.
// Keeps a 44 px close target and dismisses on outside tap / Escape.
Item {
    id: sheet

    property bool open: false
    property string title: ""
    property string subtitle: ""
    property real maxHeight: 420
    default property alias content: body.data

    readonly property int animMs: sys.ecoMode ? 90 : 170

    signal dismissed()
    signal inputFocus(var field)
    signal dismissKeyboard()

    function close() {
        sheet.open = false
        sheet.dismissed()
    }

    visible: opacity > 0.01
    opacity: sheet.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: sheet.animMs; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.58)

        MouseArea {
            anchors.fill: parent
            onClicked: sheet.close()
            Accessible.name: "Fechar"
            Accessible.role: Accessible.Button
            activeFocusOnTab: sheet.open
            Keys.onEscapePressed: sheet.close()
        }
    }

    Rectangle {
        id: card
        width: sheet.width - 24
        height: Math.min(sheet.maxHeight, sheet.height - 52)
        radius: theme.radius
        anchors.centerIn: parent
        color: Qt.rgba(0.17, 0.17, 0.18, 0.99)
        border.width: 1
        border.color: theme.border

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Row {
                width: parent.width
                height: 44
                spacing: 8

                Column {
                    width: parent.width - 44
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        width: parent.width
                        text: sheet.title
                        color: theme.text
                        font.pixelSize: 15
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: sheet.subtitle !== ""
                        width: parent.width
                        text: sheet.subtitle
                        color: theme.outline
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    width: 44
                    height: 44
                    radius: theme.radius
                    color: theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: theme.text
                        font.pixelSize: 15
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sheet.close()
                        Accessible.name: "Fechar " + sheet.title
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: sheet.open
                        Keys.onEscapePressed: sheet.close()
                    }
                }
            }

            Item {
                id: body
                width: parent.width
                height: card.height - 76
            }
        }
    }
}
