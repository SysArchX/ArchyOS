import QtQuick

// Archy OS switch: a graphite channel with a keyed knob and an LED that only
// lights when the switch is on.  The knob travels 16 px inside the channel, so
// the state is visible without reading the label.
Item {
    id: sw

    property bool checked: false
    readonly property int animMs: sys.ecoMode ? 80 : 150

    signal toggled()

    width: 40
    height: 22

    Rectangle {
        anchors.fill: parent
        radius: 3
        color: sw.checked ? Qt.rgba(theme.primary.r, theme.primary.g, theme.primary.b, 0.20) : theme.container
        border.width: 1
        border.color: sw.checked ? theme.primary : theme.hairline

        Behavior on color {
            ColorAnimation { duration: sw.animMs }
        }
        Behavior on border.color {
            ColorAnimation { duration: sw.animMs }
        }
    }

    Rectangle {
        width: 16
        height: 16
        radius: 2
        y: 3
        x: sw.checked ? parent.width - 19 : 3
        color: sw.checked ? theme.primary : theme.outline
        border.width: 1
        border.color: sw.checked ? theme.primary : theme.hairline

        Behavior on x {
            NumberAnimation { duration: sw.animMs; easing.type: Easing.OutCubic }
        }
        Behavior on color {
            ColorAnimation { duration: sw.animMs }
        }

        Rectangle {
            anchors.centerIn: parent
            width: 8
            height: 2
            color: sw.checked ? "#08090B" : theme.surface
            opacity: sw.checked ? 0.9 : 0.7
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.topMargin: -11
        anchors.bottomMargin: -11
        onClicked: sw.toggled()
        Accessible.name: sw.checked ? "Ativado" : "Desativado"
        Accessible.role: Accessible.Switch
        Accessible.checked: sw.checked
        activeFocusOnTab: true
        Keys.onReturnPressed: sw.toggled()
    }
}
