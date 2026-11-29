import QtQuick

// Archy OS section: silkscreen header with a plate tick, then one graphite
// card.  The rail replaces the grouped rounded cards of other systems.
Item {
    id: group

    property string header: ""
    property string footer: ""
    property int radius: theme.radius

    width: parent ? parent.width : 288
    height: column.height

    default property alias content: cardColumn.data

    Column {
        id: column
        width: parent.width
        spacing: 0

        Row {
            visible: group.header !== ""
            x: 2
            height: group.header !== "" ? 24 : 0
            spacing: 7

            Rectangle {
                width: 2
                height: 10
                color: theme.primary
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: group.header
                color: theme.outline
                font.pixelSize: theme.microSize
                font.bold: true
                font.capitalization: Font.AllUppercase
                font.letterSpacing: theme.capsSpacing
            }
        }

        Rectangle {
            width: column.width
            height: cardColumn.height
            radius: group.radius
            color: theme.container
            border.width: 1
            border.color: theme.border
            clip: true

            Rectangle {
                // Keyed corner: the same cut as the icon plate, at 1:1.
                width: 10
                height: 1
                color: theme.primary
                opacity: 0.55
            }

            Column {
                id: cardColumn
                width: parent.width
            }
        }

        Text {
            visible: group.footer !== ""
            x: 4
            width: column.width - 8
            topPadding: 6
            bottomPadding: 2
            text: group.footer
            color: theme.outline
            font.pixelSize: 10
            wrapMode: Text.WordWrap
        }
    }
}
