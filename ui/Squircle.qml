import QtQuick

// Archy OS squircle: the exact superellipse (exponent 3) taken from the
// reference mask.  Used as the fallback tile behind every app icon so the
// shape is identical even before artwork finishes decoding.
Canvas {
    id: squircle

    property color color1: theme.container
    property color color2: theme.container
    property color outline: "transparent"
    property real outlineWidth: 0

    width: 54
    height: 54
    antialiasing: true

    function paintSquircle() {
        var ctx = getContext("2d")
        if (!ctx)
            return
        ctx.reset()
        var w = squircle.width
        var h = squircle.height
        var cx = w / 2
        var cy = h / 2
        var rx = w / 2
        var ry = h / 2
        var steps = 96

        ctx.beginPath()
        for (var i = 0; i <= steps; i++) {
            var t = i * 2 * Math.PI / steps
            var c = Math.cos(t)
            var s = Math.sin(t)
            var x = cx + rx * (c >= 0 ? Math.pow(c, 2 / 3) : -Math.pow(-c, 2 / 3))
            var y = cy + ry * (s >= 0 ? Math.pow(s, 2 / 3) : -Math.pow(-s, 2 / 3))
            if (i === 0)
                ctx.moveTo(x, y)
            else
                ctx.lineTo(x, y)
        }
        ctx.closePath()

        if (squircle.color1 === squircle.color2) {
            ctx.fillStyle = squircle.color1
        } else {
            var fill = ctx.createLinearGradient(0, 0, w, h)
            fill.addColorStop(0, squircle.color1)
            fill.addColorStop(1, squircle.color2)
            ctx.fillStyle = fill
        }
        ctx.fill()

        if (squircle.outlineWidth > 0) {
            ctx.strokeStyle = squircle.outline
            ctx.lineWidth = squircle.outlineWidth
            ctx.stroke()
        }
    }

    onPaint: paintSquircle()
    onColor1Changed: squircle.requestPaint()
    onColor2Changed: squircle.requestPaint()
    onOutlineChanged: squircle.requestPaint()
    onOutlineWidthChanged: squircle.requestPaint()
    onWidthChanged: squircle.requestPaint()
    onHeightChanged: squircle.requestPaint()
    Component.onCompleted: squircle.requestPaint()
}
