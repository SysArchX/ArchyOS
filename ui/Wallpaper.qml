import QtQuick

// Archy OS dark wallpaper: deep navy / indigo / magenta gradients, smooth and
// grain free.  Optional user picture keeps the same dark tonal wash.
Item {
    id: wall
    clip: true

    property bool imageMode: theme.wallpaperKind === "image" && theme.wallpaperValue !== ""

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: theme.wallTop }
            GradientStop { position: 0.52; color: theme.wallMid }
            GradientStop { position: 1.0; color: theme.wallBottom }
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.22) }
            GradientStop { position: 0.6; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.32) }
        }
    }

    Image {
        anchors.fill: parent
        visible: wall.imageMode
        source: wall.imageMode ? theme.wallpaperValue : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        sourceSize.width: 320
        sourceSize.height: 480
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.30) }
            GradientStop { position: 0.42; color: Qt.rgba(0, 0, 0, 0.08) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.55) }
        }
    }
}
