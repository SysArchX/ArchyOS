import QtQuick

// Archy OS wallpaper: a graphite plate with one diagonal light wash and a
// cut-in accent caret at the top-left.  No grid, no checkerboard, no noise.
// An optional user picture receives the same accent wash.
Item {
    id: wall
    clip: true

    property bool imageMode: theme.wallpaperKind === "image" && theme.wallpaperValue !== ""

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: theme.wallTop }
            GradientStop { position: 0.48; color: theme.wallMid }
            GradientStop { position: 1.0; color: theme.wallBottom }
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
        sourceSize.width: 640
        sourceSize.height: 960
    }

    // Instrument light: one wide band of accent that falls across the top
    // third.  A rotated gradient is cheap on the VideoCore IV (one quad).
    Rectangle {
        x: -180
        y: 10
        width: 740
        height: 210
        rotation: -19
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.30; color: Qt.rgba(theme.primary.r, theme.primary.g, theme.primary.b, wall.imageMode ? 0.10 : 0.16) }
            GradientStop { position: 0.66; color: Qt.rgba(theme.primary.r, theme.primary.g, theme.primary.b, 0.04) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    // Bottom vignette keeps the dock and the rail readable over any image.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height * 0.45
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(theme.surface.r, theme.surface.g, theme.surface.b, 0.72) }
        }
    }

    // Signature caret: the accent rail starts the screen and stops partway,
    // instead of framing every panel.
    Rectangle {
        x: 0
        y: 0
        width: 2
        height: 72
        color: theme.primary
        opacity: 0.85
    }
    Rectangle {
        x: 0
        y: 72
        width: 1
        height: parent.height - 72
        color: theme.hairline
        opacity: 0.5
    }
}
