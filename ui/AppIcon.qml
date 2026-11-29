import QtQuick

// Archy OS app icon: the mark itself, printed on the surface.
//
// There is no tile: packaging/build_icons.py renders each glyph with a
// transparent field, cropped to its own bounds and fitted to one optical size,
// so the launcher reads as silkscreen markings on the board instead of a row
// of app tiles.  Bone line art with a single accent detail, one per direction
// (cobre, fósforo, cobalto), so the mark follows theme.index.
//
// Native apps resolve by app id (appIconFor), everything else by the glyph name
// its manifest declares (glyphIconFor), so an app installed later still reads as
// part of the set.  A name with no baked mark falls back to its vector glyph in
// bone, at the same optical size.
Item {
    id: root

    property string appId: ""
    property int palette: theme.index
    readonly property string appArt: root.appId !== "" ? sys.appIconFor(root.appId, root.palette) : ""
    readonly property string glyphArt: root.glyph !== "" ? sys.glyphIconFor(root.glyph, root.palette) : ""
    property string image: root.appArt !== "" ? root.appArt : root.glyphArt
    property color tint: "#A9652F"
    property color tint2: "#6E8391"
    property string glyph: "grid"
    property real size: 54
    readonly property bool artworkReady: root.image !== "" && artwork.status === Image.Ready

    width: size
    height: size

    Accessible.name: appId !== "" ? appId : glyph
    Accessible.role: Accessible.Graphic

    Image {
        id: artwork
        anchors.fill: parent
        source: root.image
        visible: root.artworkReady
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: true
        smooth: true
        mipmap: true
        sourceSize.width: Math.round(root.size * 2)
        sourceSize.height: Math.round(root.size * 2)
    }

    Icon {
        visible: !root.artworkReady
        anchors.centerIn: parent
        name: root.glyph
        size: Math.round(root.size * 0.68)
        color: theme.text
    }
}
