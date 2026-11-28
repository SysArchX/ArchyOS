import QtQuick

// iOS 18 app icon: one squircle geometry for every app.  Real artwork comes
// from icons/generated (masked & baked by packaging/build_icons.py); apps
// without artwork fall back to their gradient + vector glyph.
Item {
    id: root

    property string appId: ""
    property string image: appId !== "" ? sys.appIcon(appId) : ""
    property color tint: "#0A84FF"
    property color tint2: "#5E5CE6"
    property string glyph: "grid"
    property real size: 54
    readonly property bool artworkReady: root.image !== "" && artwork.status === Image.Ready

    width: size
    height: size

    Accessible.name: appId !== "" ? appId : glyph
    Accessible.role: Accessible.Graphic

    Rectangle {
        id: shape
        anchors.fill: parent
        radius: root.size * 15 / 54
        clip: true

        gradient: Gradient {
            GradientStop { position: 0.0; color: root.tint }
            GradientStop { position: 1.0; color: root.tint2 }
        }

        // The gradient + glyph below stay visible while the real artwork is
        // decoded off the UI thread, so no icon ever pops in as a blank tile.
        Image {
            id: artwork
            anchors.fill: parent
            source: root.image
            visible: root.artworkReady
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            smooth: true
            sourceSize.width: 108
            sourceSize.height: 108
        }

        Icon {
            visible: !root.artworkReady
            anchors.centerIn: parent
            name: root.glyph
            size: root.size * 0.46
            color: "#FFFFFF"
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.size * 15 / 54
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.10)
    }
}
