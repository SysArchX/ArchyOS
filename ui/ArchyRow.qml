import QtQuick

// Archy OS list row: square glyph plate, clear value column and the same
// tap/switch contract used across the system.
Item {
    id: row

    property string glyph: ""
    property color glyphColor: theme.primary
    property string title: ""
    property string subtitle: ""
    property string rightText: ""
    property bool showChevron: false
    property bool hasSwitch: false
    property bool checked: false
    // Local mirror so the knob moves immediately even when `checked` is bound
    // to a plain function that has no NOTIFY signal behind it.
    property bool visualChecked: checked
    property bool danger: false
    property bool divider: true
    property real trailingWidth: 8

    signal clicked()
    signal toggled()

    onCheckedChanged: row.visualChecked = row.checked
    onToggled: row.visualChecked = !row.visualChecked

    width: parent ? parent.width : 288
    height: subtitle !== "" ? 56 : 46

    Rectangle {
        anchors.fill: parent
        color: mouse.pressed && !row.hasSwitch ? theme.press : "transparent"
    }

    Item {
        id: glyphBox
        visible: row.glyph !== ""
        x: 10
        width: 28
        height: 28
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
            anchors.fill: parent
            radius: theme.radius
            color: Qt.rgba(row.glyphColor.r, row.glyphColor.g, row.glyphColor.b, 0.18)
            border.width: 1
            border.color: Qt.rgba(row.glyphColor.r, row.glyphColor.g, row.glyphColor.b, 0.45)

            Icon {
                anchors.centerIn: parent
                name: row.glyph
                size: 15
                color: row.danger ? theme.red : row.glyphColor
            }
        }
    }

    Column {
        id: labels
        x: row.glyph !== "" ? 48 : 14
        width: Math.max(80, parent.width - x - (row.hasSwitch ? 58 : (row.showChevron ? 30 : 12))
            - (row.rightText !== "" && !row.hasSwitch
                ? Math.min(84, row.rightText.length * 7 + 8) : 0))
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
            text: row.title
            color: row.danger ? theme.red : theme.text
            font.pixelSize: 13
            font.bold: true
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
        color: theme.subtext
        font.pixelSize: 12
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
    }

    Text {
        id: chevron
        visible: row.showChevron
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: "→"
        color: theme.primary
        font.pixelSize: 16
    }

    ArchySwitch {
        visible: row.hasSwitch
        checked: row.visualChecked
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        onToggled: row.toggled()
    }

    Rectangle {
        visible: row.divider
        anchors.bottom: parent.bottom
        x: row.glyph !== "" ? 48 : 14
        width: parent.width - x
        height: 1
        color: Qt.rgba(1, 1, 1, 0.07)
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.rightMargin: row.hasSwitch ? 54 : 0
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
