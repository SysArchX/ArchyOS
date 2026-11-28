import QtQuick

// iOS Settings style row: coloured glyph tile, title, subtitle, value,
// chevron or a switch.  Draws its own hairline separator.
Item {
    id: row

    property string glyph: ""
    property color glyphColor: theme.blue
    property string title: ""
    property string subtitle: ""
    property string rightText: ""
    property bool showChevron: false
    property bool hasSwitch: false
    property bool checked: false
    property bool danger: false
    property bool divider: true
    property real trailingWidth: 8

    signal clicked()
    signal toggled()

    width: parent ? parent.width : 288
    height: subtitle !== "" ? 54 : 44

    Rectangle {
        anchors.fill: parent
        color: mouse.pressed && !row.hasSwitch ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
    }

    Item {
        id: glyphBox
        visible: row.glyph !== ""
        x: 12
        width: 28
        height: 28
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
            anchors.fill: parent
            radius: 7
            color: row.danger ? theme.red : row.glyphColor
        }
        Icon {
            anchors.centerIn: parent
            name: row.glyph
            size: 15
            color: "#FFFFFF"
        }
    }

    Column {
        id: labels
        x: row.glyph !== "" ? 50 : 16
        width: parent.width - x - (row.hasSwitch ? 60 : (row.showChevron ? 32 : 14))
            - (row.rightText !== "" && !row.hasSwitch
                ? Math.min(82, row.rightText.length * 7 + 8) : 0)
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Text {
            text: row.title
            color: row.danger ? theme.red : theme.text
            font.pixelSize: 13
            elide: Text.ElideRight
            width: parent.width
        }
        Text {
            visible: row.subtitle !== ""
            text: row.subtitle
            color: theme.outline
            font.pixelSize: 11
            elide: Text.ElideRight
            width: parent.width
        }
    }

    Text {
        visible: row.rightText !== "" && !row.hasSwitch
        anchors.right: row.showChevron ? chevron.left : parent.right
        anchors.rightMargin: row.showChevron ? 8 : 14
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 78)
        text: row.rightText
        color: theme.outline
        font.pixelSize: 12
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
    }

    Icon {
        id: chevron
        visible: row.showChevron
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron-right"
        size: 12
        color: theme.outline
        opacity: 0.8
    }

    IOSSwitch {
        visible: row.hasSwitch
        checked: row.checked
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        onToggled: row.toggled()
    }

    Rectangle {
        visible: row.divider
        anchors.bottom: parent.bottom
        x: row.glyph !== "" ? 50 : 16
        width: parent.width - x
        height: 1
        color: theme.separator
        opacity: 0.5
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        onClicked: {
            if (row.hasSwitch)
                row.toggled()
            else
                row.clicked()
        }
        Accessible.name: row.title + (row.subtitle !== "" ? ", " + row.subtitle : "")
        Accessible.role: row.hasSwitch ? Accessible.Switch : Accessible.Button
        Accessible.checked: row.hasSwitch && row.checked
        activeFocusOnTab: true
        Keys.onReturnPressed: {
            if (row.hasSwitch) row.toggled()
            else row.clicked()
        }
    }
}
