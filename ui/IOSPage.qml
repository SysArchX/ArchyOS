import QtQuick

// iOS navigation page: compact bar with a blue "< Voltar", optional large
// title, and a content area every app fills.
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
        height: 44
        color: "transparent"

        Item {
            id: backZone
            visible: page.showBack
            x: 4
            y: 0
            width: 92
            height: nav.height

            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: 8
                spacing: 2

                Icon {
                    name: "chevron-left"
                    size: 13
                    color: theme.blue
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: page.backLabel
                    color: theme.blue
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                onClicked: page.backRequested()
                Accessible.name: "Voltar"
                Accessible.role: Accessible.Button
                activeFocusOnTab: page.showBack
                Keys.onReturnPressed: page.backRequested()
            }
        }

        Text {
            visible: page.largeTitle === ""
            anchors.centerIn: parent
            text: page.title
            color: theme.text
            font.pixelSize: 14
            font.bold: true
            elide: Text.ElideRight
            width: parent.width - 154
            horizontalAlignment: Text.AlignHCenter
        }

        Text {
            visible: page.rightLabel !== ""
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: page.rightLabel
            color: theme.blue
            font.pixelSize: 13

            MouseArea {
                anchors.fill: parent
                anchors.margins: -14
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
        x: 16
        y: nav.height - 2
        text: page.largeTitle
        color: theme.text
        font.pixelSize: 24
        font.bold: true
    }

    Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        y: bigTitle.visible ? bigTitle.y + bigTitle.height + 6 : nav.height
        height: parent.height - y
    }
}
