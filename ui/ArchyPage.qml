import QtQuick

// Archy OS navigation page: a silkscreen header, a keyed back plate and an
// optional kicker above the large title.  No stock toolbar, no system chrome.
Item {
    id: page

    property string title: ""
    property string kicker: ""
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
        height: 44
        color: theme.surface

        Rectangle {
            x: 0
            y: 0
            width: 2
            height: parent.height
            color: theme.primary
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: theme.hairline
            opacity: 0.6
        }

        Item {
            id: backZone
            visible: page.showBack
            x: 8
            width: 92
            height: nav.height

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Squircle {
                    width: 24
                    height: 24
                    color1: mouse.pressed ? theme.press : "transparent"
                    color2: mouse.pressed ? theme.press : "transparent"
                    outline: theme.hairline
                    outlineWidth: 1

                    Icon {
                        anchors.centerIn: parent
                        name: "back"
                        size: 12
                        color: theme.primary
                    }
                }

                Text {
                    text: page.backLabel
                    color: theme.primary
                    font.pixelSize: 11
                    font.bold: true
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.9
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
            x: page.showBack ? 108 : 20
            width: parent.width - (page.showBack ? 126 : 40) - (page.rightLabel !== "" ? 72 : 0)
            anchors.verticalCenter: parent.verticalCenter
            text: page.title
            color: theme.text
            font.pixelSize: 11
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.1
            elide: Text.ElideRight
        }

        Text {
            visible: page.rightLabel !== ""
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: page.rightLabel
            color: theme.primary
            font.pixelSize: 11
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 0.8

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

    Item {
        id: titleBlock
        visible: page.largeTitle !== ""
        x: 14
        y: nav.height + 10
        width: parent.width - 28
        height: kickerText.visible ? 52 : 34

        Rectangle {
            id: kickerBar
            visible: kickerText.visible
            x: 0
            y: 3
            width: 14
            height: 2
            color: theme.primary
        }

        Text {
            id: kickerText
            visible: page.kicker !== ""
            x: 20
            y: 0
            width: parent.width - 20
            text: page.kicker
            color: theme.primary
            font.pixelSize: theme.microSize
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: theme.capsSpacing
            elide: Text.ElideRight
        }

        Text {
            id: bigTitle
            x: 0
            y: kickerText.visible ? 16 : 0
            width: parent.width
            text: page.largeTitle
            color: theme.text
            font.pixelSize: 22
            font.weight: Font.DemiBold
            font.letterSpacing: -0.3
            elide: Text.ElideRight
        }
    }

    Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        y: titleBlock.visible ? titleBlock.y + titleBlock.height + 10 : nav.height + 6
        height: parent.height - y
    }
}
