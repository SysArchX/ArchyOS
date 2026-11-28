import QtQuick

// iOS grouped list: small uppercase header, #1C1C1E rounded card, footer.
Item {
    id: group

    property string header: ""
    property string footer: ""
    property int radius: 12

    width: parent ? parent.width : 288
    height: column.height

    default property alias content: cardColumn.data

    Column {
        id: column
        width: parent.width
        spacing: 0

        Text {
            visible: group.header !== ""
            x: 16
            height: group.header !== "" ? 22 : 0
            verticalAlignment: Text.AlignBottom
            text: group.header.toUpperCase()
            color: theme.outline
            font.pixelSize: 11
            font.letterSpacing: 0.4
        }

        Rectangle {
            width: column.width
            height: cardColumn.height
            radius: group.radius
            color: theme.container
            clip: true

            Column {
                id: cardColumn
                width: parent.width
            }
        }

        Text {
            visible: group.footer !== ""
            x: 16
            width: column.width - 32
            topPadding: 6
            bottomPadding: 2
            text: group.footer
            color: theme.outline
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
    }
}
