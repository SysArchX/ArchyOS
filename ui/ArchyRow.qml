import QtQuick

// Archy OS list row: silkscreen glyph, value column and the same tap/switch
// contract used across the system.
//
// The glyph is printed bare, like the launcher marks: no tile, no outline.  It
// stays muted bone so the row text leads and the accent is reserved for state,
// which is what keeps a long settings list from looking like a colour chart.
Item {
    id: row

    property string glyph: ""
    // Set for apps that ship their own artwork (Arch packages): the row prints
    // the app's real icon instead of a glyph.
    property string appId: ""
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
    height: subtitle !== "" ? 54 : 46

    Rectangle {
        x: 0
        width: 2
        height: parent.height
        color: row.danger ? theme.red : theme.primary
        opacity: mouse.pressed && !row.hasSwitch ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 90 } }
    }

    Rectangle {
        anchors.fill: parent
        color: mouse.pressed && !row.hasSwitch ? theme.press : "transparent"
    }

    Icon {
        visible: row.glyph !== "" && row.appId === ""
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        name: row.glyph
        size: 18
        color: row.danger ? theme.red : theme.subtext
    }

    AppIcon {
        visible: row.appId !== ""
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        size: 22
        appId: row.appId
    }

    Column {
        id: labels
        x: (row.glyph !== "" || row.appId !== "") ? 42 : 14
        width: Math.max(80, parent.width - x - (row.hasSwitch ? 58 : (row.showChevron ? 28 : 12))
            - (row.rightText !== "" && !row.hasSwitch
                ? Math.min(84, row.rightText.length * 7 + 8) : 0))
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
            text: row.title
            color: row.danger ? theme.red : theme.text
            font.pixelSize: 13
            font.weight: Font.Medium
            elide: Text.ElideRight
            width: parent.width
        }
        Text {
            visible: row.subtitle !== ""
            text: row.subtitle
            color: theme.outline
            font.pixelSize: 10
            elide: Text.ElideRight
            width: parent.width
        }
    }

    Text {
        visible: row.rightText !== "" && !row.hasSwitch
        anchors.right: row.showChevron ? chevron.left : parent.right
        anchors.rightMargin: row.showChevron ? 6 : 14
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 78)
        text: row.rightText
        color: theme.subtext
        font.pixelSize: 11
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
    }

    Icon {
        id: chevron
        visible: row.showChevron
        anchors.right: parent.right
        anchors.rightMargin: 11
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron-right"
        size: 11
        color: theme.outline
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
        x: (row.glyph !== "" || row.appId !== "") ? 42 : 14
        width: parent.width - x
        height: 1
        color: theme.border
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
