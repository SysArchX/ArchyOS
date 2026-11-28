import QtQuick

// Archy OS navigation page.  Own chrome: left title rail, square back target
// and a quiet header, with no Archy OS/Android conventions baked in.
Item {
    id: page

    property string title: ""
    property string largeTitle: ""
    property bool showBack: true
    property string backLabel: "Voltar"
    property string rightLabel: ""

    signal backRequested()
    signal rightClicked()

    default property alias content: body.data

    Rectangle {
        id: nav
        width: parent.width
        height: 46
        color: theme.surface

        Rectangle {
            x: 0
            y: 0
            width: 3
            height: parent.height
            color: theme.primary
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Qt.rgba(1, 1, 1, 0.07)
        }

        Item {
            id: backZone
            visible: page.showBack
            x: 8
            width: 88
            height: nav.height

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Rectangle {
                    width: 26
                    height: 26
                    radius: theme.radius
                    color: mouse.pressed ? theme.high : "transparent"
                    border.width: 1
                    border.color: theme.border

                    Icon {
                        anchors.centerIn: parent
                        name: "back"
                        size: 13
                        color: theme.primary
                    }
                }

                Text {
                    text: page.backLabel
                    color: theme.primary
                    font.pixelSize: 12
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: mouse
                anchors.fill: parent
                anchors.margins: -6
                onClicked: page.backRequested()
                Accessible.name: page.backLabel
                Accessible.role: Accessible.Button
                activeFocusOnTab: page.showBack
                Keys.onReturnPressed: page.backRequested()
            }
        }

        Text {
            visible: page.largeTitle === ""
            x: page.showBack ? 104 : 20
            width: parent.width - (page.showBack ? 120 : 40) - (page.rightLabel !== "" ? 76 : 0)
            anchors.verticalCenter: parent.verticalCenter
            text: page.title
            color: theme.text
            font.pixelSize: 14
            font.bold: true
            elide: Text.ElideRight
        }

        Text {
            visible: page.rightLabel !== ""
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: page.rightLabel
            color: theme.primary
            font.pixelSize: 12
            font.bold: true

            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                onClicked: page.rightClicked()
                Accessible.name: page.rightLabel
                Accessible.role: Accessible.Button
                activeFocusOnTab: page.rightLabel !== ""
                Keys.onReturnPressed: page.rightClicked()
            }
        }
    }

    Text {
        id: bigTitle
        visible: page.largeTitle !== ""
        x: 18
        y: nav.height + 14
        width: parent.width - 36
        text: page.largeTitle
        color: theme.text
        font.pixelSize: 23
        font.bold: true
        elide: Text.ElideRight
    }

    Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        y: bigTitle.visible ? bigTitle.y + bigTitle.height + 12 : nav.height + 8
        height: parent.height - y
    }
}
