import QtQuick

// Archy OS app icon: one rounded-square tile for every app.  Artwork from
// icons/generated is already contained inside that shape with transparent
// corners; apps without artwork fall back to a matching tile + vector glyph.
Item {
    id: root

    property string appId: ""
    property string image: appId !== "" ? sys.appIcon(appId) : ""
    property color tint: "#A9652F"
    property color tint2: "#6E8391"
    property string glyph: "grid"
    property real size: 54
    readonly property bool artworkReady: root.image !== "" && artwork.status === Image.Ready

    width: size
    height: size

    Accessible.name: appId !== "" ? appId : glyph
    Accessible.role: Accessible.Graphic

    Squircle {
        id: shape
        anchors.fill: parent
        visible: !root.artworkReady
        color1: root.tint
        color2: root.tint2
    }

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

    Squircle {
        anchors.fill: parent
        color1: "transparent"
        color2: "transparent"
        outline: theme.border
        outlineWidth: 1
    }
}
