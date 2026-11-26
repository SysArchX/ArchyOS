import QtQuick

Item {
    id: bar
    height: 6

    property real value: 0
    property color barColor: theme.primary

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: theme.high
    }

    Rectangle {
        width: Math.max(0, Math.min(1, bar.value / 100)) * parent.width
        height: parent.height
        radius: height / 2
        color: bar.barColor
        Behavior on width {
            NumberAnimation { duration: sys.ecoMode ? 90 : 220; easing.type: Easing.OutCubic }
        }
    }
}
