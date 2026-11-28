import QtQuick

// Archy OS section: a labelled panel with a left rail instead of the grouped
// rounded cards used by other systems.
Item {
    id: group

    property string header: ""
    property string footer: ""
    property int radius: 10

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
            height: group.header !== "" ? 26 : 0
            spacing: 8

            Rectangle {
                width: 3
                height: 12
                anchors.verticalCenter: parent.verticalCenter
                color: theme.primary
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: group.header
                color: theme.subtext
                font.pixelSize: 12
                font.bold: true
                font.letterSpacing: 0.4
            }
        }

        Rectangle {
            width: column.width
            height: cardColumn.height
            radius: group.radius
            color: theme.container
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.08)
            clip: true

            Column {
                id: cardColumn
                width: parent.width
            }
        }

        Text {
            visible: group.footer !== ""
            x: 4
            width: column.width - 8
            topPadding: 7
            bottomPadding: 2
            text: group.footer
            color: theme.outline
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
    }
}
