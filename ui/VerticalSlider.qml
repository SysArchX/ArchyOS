import QtQuick

// Archy OS Control Center vertical slider: solid track that fills from the
// bottom with the accent colour, glyph pinned to the bottom edge.
Item {
    id: slider

    property real value: 50
    property string glyph: "sun"
    property color activeColor: theme.primary
    readonly property int animMs: sys.ecoMode ? 55 : 70

    signal moved(real value)

    width: 60
    height: 140

    Rectangle {
        anchors.fill: parent
        radius: theme.radius
        color: theme.container
        border.width: 1
        border.color: theme.border
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Math.max(24, (slider.value / 100) * parent.height)
        radius: theme.radius
        color: slider.activeColor
        opacity: 0.92

        Behavior on height {
            NumberAnimation { duration: slider.animMs }
        }
    }

    Icon {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        name: slider.glyph
        size: 20
        color: "#FFFFFF"
    }

    MouseArea {
        anchors.fill: parent

        function apply(mouse) {
            var ratio = 1 - Math.max(0, Math.min(1, mouse.y / slider.height))
            var next = Math.round(ratio * 100)
            if (next !== slider.value) {
                slider.value = next
                slider.moved(next)
            }
        }

        onPressed: (mouse) => apply(mouse)
        onPositionChanged: (mouse) => { if (pressed) apply(mouse) }
        onReleased: (mouse) => apply(mouse)
    }
}
