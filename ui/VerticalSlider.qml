import QtQuick

// Archy OS Control Center vertical slider: rounded track that fills from the
// bottom, glyph pinned to the bottom edge and adapting to the fill colour.
Item {
    id: slider

    property real value: 50
    property string glyph: "sun"
    property color activeColor: "#FFFFFF"
    readonly property int animMs: sys.ecoMode ? 55 : 70

    signal moved(real value)

    width: 60
    height: 140

    Rectangle {
        anchors.fill: parent
        radius: 22
        color: Qt.rgba(1, 1, 1, 0.10)
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Math.max(24, (slider.value / 100) * parent.height)
        radius: 22
        color: slider.activeColor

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
        color: slider.value > 22 ? "#1C1C1E" : "#FFFFFF"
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
