import QtQuick

// iOS 18 switch, 44x26 with the round knob and springy travel.  The touch
// surface is 44x44 even though the visual track is only 26 px tall.
Item {
    id: sw

    property bool checked: false
    readonly property int animMs: sys.ecoMode ? 80 : 190

    signal toggled()

    width: 44
    height: 26

    Rectangle {
        anchors.fill: parent
        radius: 13
        color: sw.checked ? theme.green : theme.fill

        Behavior on color {
            ColorAnimation { duration: sw.animMs }
        }
    }

    Rectangle {
        width: 22
        height: 22
        radius: 11
        y: 2
        x: sw.checked ? parent.width - 24 : 2
        color: "#FFFFFF"

        Behavior on x {
            NumberAnimation {
                duration: sw.animMs
                easing.type: Easing.OutBack
                easing.overshoot: sys.ecoMode ? 1.0 : 1.1
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.topMargin: -9
        anchors.bottomMargin: -9
        onClicked: sw.toggled()
        Accessible.name: sw.checked ? "Ativado" : "Desativado"
        Accessible.role: Accessible.Switch
        Accessible.checked: sw.checked
        activeFocusOnTab: true
        Keys.onReturnPressed: sw.toggled()
    }
}
