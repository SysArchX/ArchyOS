import QtQuick

// Archy OS wallpaper: graphite gradient plus a quiet structural grid.  The
// optional user picture receives the same accent wash, never a black scrim.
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

    // Accent wash replaces the old black overlay: it keeps text readable while
    // preserving the colour of the wallpaper underneath.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(theme.primary.r, theme.primary.g, theme.primary.b, 0.10) }
            GradientStop { position: 0.55; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(theme.surface.r, theme.surface.g, theme.surface.b, 0.45) }
        }
    }

    // Structural grid: Archy OS geometry instead of a generic soft blur.
    Repeater {
        model: Math.ceil(wall.width / 40) + 1
        delegate: Rectangle {
            x: index * 40
            width: 1
            height: wall.height
            color: theme.border
            opacity: 0.35
        }
    }
    Repeater {
        model: Math.ceil(wall.height / 40) + 1
        delegate: Rectangle {
            y: index * 40
            width: wall.width
            height: 1
            color: theme.border
            opacity: 0.25
        }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        width: 3
        height: parent.height
        color: theme.primary
        opacity: 0.55
    }
}
