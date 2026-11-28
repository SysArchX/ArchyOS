import QtQuick

// Archy OS slider: low rectangular rail and square handle.
Item {
    id: slider

    property real value: 50
    property real from: 0
    property real to: 100
    property real step: 1
    property color fillColor: theme.primary
    property color trackColor: theme.fill
    readonly property int animMs: sys.ecoMode ? 60 : 90

    signal moved(real value)

    height: 30

    function valueAt(px) {
        var ratio = Math.max(0, Math.min(1, px / Math.max(1, width)))
        var raw = slider.from + ratio * (slider.to - slider.from)
        var snapped = Math.round(raw / slider.step) * slider.step
        return Math.max(slider.from, Math.min(slider.to, snapped))
    }

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 3
        color: slider.trackColor
    }

    Rectangle {
        anchors.verticalCenter: track.verticalCenter
        width: (slider.value - slider.from) / Math.max(0.001, slider.to - slider.from) * track.width
        height: 3
        color: slider.fillColor
        Behavior on width {
            NumberAnimation { duration: slider.animMs }
        }
    }

    Rectangle {
        width: 14
        height: 14
        radius: theme.radius
        color: theme.text
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, 0.35)
        anchors.verticalCenter: parent.verticalCenter
        x: (slider.value - slider.from) / Math.max(0.001, slider.to - slider.from) * (track.width - 14)

        Behavior on x {
            enabled: !pointer.pressed
            NumberAnimation { duration: slider.animMs }
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        anchors.topMargin: -8
        anchors.bottomMargin: -8
        preventStealing: true

        function apply(mouse) {
            var next = slider.valueAt(mouse.x)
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
