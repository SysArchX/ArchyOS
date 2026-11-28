import QtQuick

// Archy OS switch: rectangular track and square knob, with a full 44 px
// touch target.  Keeps the same checked/toggled contract as before.
Item {
    id: sw

    property bool checked: false
    readonly property int animMs: sys.ecoMode ? 80 : 150

    signal toggled()

    width: 42
    height: 22

    Rectangle {
        anchors.fill: parent
        radius: theme.radius
        color: sw.checked ? theme.primary : theme.fill
        border.width: 1
        border.color: sw.checked ? Qt.rgba(1, 1, 1, 0.18) : theme.press

        Behavior on color {
            ColorAnimation { duration: sw.animMs }
        }
    }

    Rectangle {
        width: 14
        height: 14
        radius: theme.radius
        y: 3
        x: sw.checked ? parent.width - 17 : 3
        color: sw.checked ? "#FFFFFF" : theme.subtext

        Behavior on x {
            NumberAnimation { duration: sw.animMs }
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
