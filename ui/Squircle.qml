import QtQuick

// Archy OS app tile: a square with soft corners (10 px radius at 54 px), the
// same geometry used by the PNGs in icons/generated.  The legacy filename is
// kept for compatibility; the superellipse was replaced because its steep
// corners cut the Papirus artwork.  Used behind every app icon while the
// artwork decodes and as the 1 px outline around the finished tile.
Canvas {
    id: tile

    property color color1: theme.container
    property color color2: theme.container
    property color outline: "transparent"
    property real outlineWidth: 0

    width: 54
    height: 54
    antialiasing: true

    function paintTile() {
        var ctx = getContext("2d")
        if (!ctx)
            return
        ctx.reset()
        var w = tile.width
        var h = tile.height
        var radius = Math.min(w, h) * (20 / 108)

        ctx.beginPath()
        ctx.moveTo(radius, 0)
        ctx.lineTo(w - radius, 0)
        ctx.quadraticCurveTo(w, 0, w, radius)
        ctx.lineTo(w, h - radius)
        ctx.quadraticCurveTo(w, h, w - radius, h)
        ctx.lineTo(radius, h)
        ctx.quadraticCurveTo(0, h, 0, h - radius)
        ctx.lineTo(0, radius)
        ctx.quadraticCurveTo(0, 0, radius, 0)
        ctx.closePath()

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
    onWidthChanged: tile.requestPaint()
    onHeightChanged: tile.requestPaint()
    Component.onCompleted: tile.requestPaint()
}
