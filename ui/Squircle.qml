import QtQuick

// Archy OS plate: a keyed chip.
//
// Two opposite corners are cut at 45 degrees (top-left and bottom-right) and
// the other two keep a small radius, so the silhouette reads as a physical
// plate that only fits one way.  It is deliberately neither a squircle nor a
// rounded square; the PNGs in icons/generated use the same path, so the plate
// behind an icon and the artwork itself share one outline.
//
// The filename is kept because AppIcon already imports it.
Canvas {
    id: tile

    property color color1: theme.container
    property color color2: theme.container
    property color outline: "transparent"
    property real outlineWidth: 0
    property real chamfer: theme.chipChamfer
    property real corner: theme.chipCorner

    width: 54
    height: 54
    antialiasing: true

    function buildPath(ctx, w, h) {
        var c = Math.min(w, h) * tile.chamfer
        var r = Math.min(w, h) * tile.corner
        ctx.beginPath()
        ctx.moveTo(c, 0)
        ctx.lineTo(w - r, 0)
        ctx.quadraticCurveTo(w, 0, w, r)
        ctx.lineTo(w, h - c)
        ctx.lineTo(w - c, h)
        ctx.lineTo(r, h)
        ctx.quadraticCurveTo(0, h, 0, h - r)
        ctx.lineTo(0, c)
        ctx.closePath()
    }

    function paintTile() {
        var ctx = getContext("2d")
        if (!ctx)
            return
        ctx.reset()
        var w = tile.width
        var h = tile.height
        tile.buildPath(ctx, w, h)

        if (tile.color1 === tile.color2) {
            ctx.fillStyle = tile.color1
        } else {
            var fill = ctx.createLinearGradient(0, 0, w, h)
            fill.addColorStop(0, tile.color1)
            fill.addColorStop(1, tile.color2)
            ctx.fillStyle = fill
        }
        ctx.fill()

        if (tile.outlineWidth > 0) {
            ctx.strokeStyle = tile.outline
            ctx.lineWidth = tile.outlineWidth
            ctx.stroke()
        }
    }

    onPaint: paintTile()
    onColor1Changed: tile.requestPaint()
    onColor2Changed: tile.requestPaint()
    onOutlineChanged: tile.requestPaint()
    onOutlineWidthChanged: tile.requestPaint()
    onChamferChanged: tile.requestPaint()
    onCornerChanged: tile.requestPaint()
    onWidthChanged: tile.requestPaint()
    onHeightChanged: tile.requestPaint()
    Component.onCompleted: tile.requestPaint()
}
