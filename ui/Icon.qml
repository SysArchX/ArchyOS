import QtQuick

// Vector icon set drawn on a 24x24 design grid, Material Symbols inspired.
Item {
    id: icon
    property string name: "circle"
    property color color: theme.text
    property real size: 24

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        function rr(ctx, x, y, w, h, r) {
            r = Math.min(r, w / 2, h / 2)
            ctx.beginPath()
            ctx.moveTo(x + r, y)
            ctx.lineTo(x + w - r, y)
            ctx.arcTo(x + w, y, x + w, y + r, r)
            ctx.lineTo(x + w, y + h - r)
            ctx.arcTo(x + w, y + h, x + w - r, y + h, r)
            ctx.lineTo(x + r, y + h)
            ctx.arcTo(x, y + h, x, y + h - r, r)
            ctx.lineTo(x, y + r)
            ctx.arcTo(x, y, x + r, y, r)
            ctx.closePath()
        }

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (width < 2 || height < 2)
                return
            ctx.save()
            ctx.scale(width / 24, height / 24)
            ctx.lineWidth = 1.9
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.strokeStyle = icon.color
            ctx.fillStyle = icon.color

            var n = icon.name

            if (n === "monitor") {
                ctx.beginPath()
                ctx.moveTo(2.5, 12)
                ctx.lineTo(6.5, 12)
                ctx.lineTo(9, 6.5)
                ctx.lineTo(12.5, 18)
                ctx.lineTo(15, 9.5)
                ctx.lineTo(17, 13.5)
                ctx.lineTo(21.5, 13.5)
                ctx.stroke()
            } else if (n === "files") {
                rr(ctx, 2.5, 4.5, 8, 4, 1.6)
                ctx.stroke()
                rr(ctx, 2.5, 7, 19, 13, 2.6)
                ctx.stroke()
            } else if (n === "terminal") {
                rr(ctx, 2.5, 4, 19, 16, 3)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(6.8, 9)
                ctx.lineTo(9.8, 12)
                ctx.lineTo(6.8, 15)
                ctx.moveTo(12, 15.2)
                ctx.lineTo(17, 15.2)
                ctx.stroke()
            } else if (n === "wifi") {
                ctx.beginPath()
                ctx.arc(12, 17.4, 1.7, 0, Math.PI * 2)
                ctx.fill()
                ctx.lineWidth = 2
                ctx.beginPath()
                ctx.arc(12, 17.8, 5.4, -Math.PI * 0.78, -Math.PI * 0.22)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 17.8, 10.2, -Math.PI * 0.8, -Math.PI * 0.2)
                ctx.stroke()
            } else if (n === "notes") {
                rr(ctx, 4, 2.5, 16, 19, 2.8)
                ctx.stroke()
                ctx.lineWidth = 1.7
                ctx.beginPath()
                ctx.moveTo(8, 8)
                ctx.lineTo(16, 8)
                ctx.moveTo(8, 12.2)
                ctx.lineTo(16, 12.2)
                ctx.moveTo(8, 16.4)
                ctx.lineTo(12.5, 16.4)
                ctx.stroke()
            } else if (n === "settings") {
                ctx.beginPath()
                ctx.arc(12, 12, 3.2, 0, Math.PI * 2)
                ctx.stroke()
                for (var i = 0; i < 8; i++) {
                    var a = i * Math.PI / 4
                    ctx.beginPath()
                    ctx.moveTo(12 + Math.cos(a) * 5.6, 12 + Math.sin(a) * 5.6)
                    ctx.lineTo(12 + Math.cos(a) * 9.2, 12 + Math.sin(a) * 9.2)
                    ctx.stroke()
                }
                ctx.beginPath()
                ctx.arc(12, 12, 9.6, 0, Math.PI * 2)
                ctx.stroke()
            } else if (n === "power") {
                ctx.beginPath()
                ctx.arc(12, 12.6, 7.2, -Math.PI * 0.34, Math.PI * 1.34)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(12, 3.2)
                ctx.lineTo(12, 11.2)
                ctx.stroke()
            } else if (n === "grid") {
                rr(ctx, 3, 3, 7.5, 7.5, 2)
                ctx.fill()
                rr(ctx, 13.5, 3, 7.5, 7.5, 2)
                ctx.fill()
                rr(ctx, 3, 13.5, 7.5, 7.5, 2)
                ctx.fill()
                rr(ctx, 13.5, 13.5, 7.5, 7.5, 2)
                ctx.fill()
            } else if (n === "apps") {
                for (var y = 0; y < 3; y++) {
                    for (var x = 0; x < 3; x++) {
                        ctx.beginPath()
                        ctx.arc(6 + x * 6, 6 + y * 6, 1.7, 0, Math.PI * 2)
                        ctx.fill()
                    }
                }
            } else if (n === "search") {
                ctx.beginPath()
                ctx.arc(10.8, 10.8, 6.2, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(15.4, 15.4)
                ctx.lineTo(20.4, 20.4)
                ctx.stroke()
            } else if (n === "back" || n === "chevron-left") {
                ctx.beginPath()
                ctx.moveTo(15, 4.5)
                ctx.lineTo(8, 12)
                ctx.lineTo(15, 19.5)
                ctx.stroke()
            } else if (n === "chevron-right") {
                ctx.beginPath()
                ctx.moveTo(9, 4.5)
                ctx.lineTo(16, 12)
                ctx.lineTo(9, 19.5)
                ctx.stroke()
            } else if (n === "chevron-down") {
                ctx.beginPath()
                ctx.moveTo(5.5, 9)
                ctx.lineTo(12, 15.5)
                ctx.lineTo(18.5, 9)
                ctx.stroke()
            } else if (n === "chevron-up" || n === "arrow-up") {
                ctx.beginPath()
                ctx.moveTo(5.5, 15)
                ctx.lineTo(12, 8.5)
                ctx.lineTo(18.5, 15)
                ctx.stroke()
            } else if (n === "arrow-down") {
                ctx.beginPath()
                ctx.moveTo(12, 4)
                ctx.lineTo(12, 20)
                ctx.moveTo(6, 14)
                ctx.lineTo(12, 20)
                ctx.lineTo(18, 14)
                ctx.stroke()
            } else if (n === "backspace") {
                ctx.beginPath()
                ctx.moveTo(8.2, 5.5)
                ctx.lineTo(21, 5.5)
                ctx.lineTo(21, 18.5)
                ctx.lineTo(8.2, 18.5)
                ctx.lineTo(2.5, 12)
                ctx.closePath()
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(11.5, 9.5)
                ctx.lineTo(17, 14.5)
                ctx.moveTo(17, 9.5)
                ctx.lineTo(11.5, 14.5)
                ctx.stroke()
            } else if (n === "shift") {
                ctx.beginPath()
                ctx.moveTo(12, 3)
                ctx.lineTo(20.5, 12)
                ctx.lineTo(15.2, 12)
                ctx.lineTo(15.2, 20.5)
                ctx.lineTo(8.8, 20.5)
                ctx.lineTo(8.8, 12)
                ctx.lineTo(3.5, 12)
                ctx.closePath()
                ctx.stroke()
            } else if (n === "close") {
                ctx.beginPath()
                ctx.moveTo(6, 6)
                ctx.lineTo(18, 18)
                ctx.moveTo(18, 6)
                ctx.lineTo(6, 18)
                ctx.stroke()
            } else if (n === "plus") {
                ctx.beginPath()
                ctx.moveTo(12, 4.5)
                ctx.lineTo(12, 19.5)
                ctx.moveTo(4.5, 12)
                ctx.lineTo(19.5, 12)
                ctx.stroke()
            } else if (n === "trash") {
                ctx.beginPath()
                ctx.moveTo(3.5, 6.5)
                ctx.lineTo(20.5, 6.5)
                ctx.moveTo(9.5, 6.5)
                ctx.lineTo(9.5, 3.5)
                ctx.lineTo(14.5, 3.5)
                ctx.lineTo(14.5, 6.5)
                ctx.stroke()
                rr(ctx, 5.5, 6.5, 13, 14, 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(10, 10.5)
                ctx.lineTo(10, 17)
                ctx.moveTo(14, 10.5)
                ctx.lineTo(14, 17)
                ctx.stroke()
            } else if (n === "share") {
                ctx.beginPath()
                ctx.moveTo(7.2, 10.8)
                ctx.lineTo(16.4, 6.6)
                ctx.moveTo(7.2, 13.2)
                ctx.lineTo(16.4, 17.4)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(5.2, 12, 2.4, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(18.4, 5.6, 2.4, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(18.4, 18.4, 2.4, 0, Math.PI * 2)
                ctx.fill()
            } else if (n === "refresh") {
                ctx.beginPath()
                ctx.arc(12, 12, 7.6, -0.6, 4.4)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(18.4, 3.4)
                ctx.lineTo(19.2, 9.4)
                ctx.lineTo(13.4, 8.2)
                ctx.stroke()
            } else if (n === "sun") {
                ctx.beginPath()
                ctx.arc(12, 12, 3.8, 0, Math.PI * 2)
                ctx.fill()
                for (var s = 0; s < 8; s++) {
                    var ang = s * Math.PI / 4
                    ctx.beginPath()
                    ctx.moveTo(12 + Math.cos(ang) * 6.6, 12 + Math.sin(ang) * 6.6)
                    ctx.lineTo(12 + Math.cos(ang) * 9.4, 12 + Math.sin(ang) * 9.4)
                    ctx.stroke()
                }
            } else if (n === "bluetooth") {
                ctx.beginPath()
                ctx.moveTo(8, 7.5)
                ctx.lineTo(16.5, 16.5)
                ctx.lineTo(12, 20.5)
                ctx.lineTo(12, 3.5)
                ctx.lineTo(16.5, 7.5)
                ctx.lineTo(8, 16.5)
                ctx.stroke()
            } else if (n === "lock") {
                rr(ctx, 4.5, 10.5, 15, 10.5, 3)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 10.5, 4.6, Math.PI, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 15.5, 1.3, 0, Math.PI * 2)
                ctx.fill()
            } else if (n === "unlock") {
                rr(ctx, 4.5, 10.5, 15, 10.5, 3)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(15.2, 10.5, 4.4, Math.PI * 1.05, Math.PI * 1.75)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 15.5, 1.3, 0, Math.PI * 2)
                ctx.fill()
            } else if (n === "signal") {
                for (var b = 0; b < 4; b++) {
                    var bh = 3.5 + b * 3.4
                    rr(ctx, 3 + b * 5, 19.5 - bh, 3.4, bh, 1)
                    ctx.fill()
                }
            } else if (n === "battery") {
                rr(ctx, 2.5, 8, 16.5, 9, 2.6)
                ctx.stroke()
                rr(ctx, 5, 10.5, 9.5, 4, 1)
                ctx.fill()
                rr(ctx, 20, 10.5, 2, 4, 1)
                ctx.fill()
            } else if (n === "clock") {
                ctx.beginPath()
                ctx.arc(12, 12, 9, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(12, 6.5)
                ctx.lineTo(12, 12.4)
                ctx.lineTo(16.4, 14.6)
                ctx.stroke()
            } else if (n === "home") {
                ctx.beginPath()
                ctx.moveTo(3.5, 11)
                ctx.lineTo(12, 3.5)
                ctx.lineTo(20.5, 11)
                ctx.moveTo(5.5, 10)
                ctx.lineTo(5.5, 20)
                ctx.lineTo(18.5, 20)
                ctx.lineTo(18.5, 10)
                ctx.stroke()
            } else if (n === "edit") {
                ctx.beginPath()
                ctx.moveTo(4, 20)
                ctx.lineTo(4.8, 15)
                ctx.lineTo(15.4, 4.4)
                ctx.lineTo(19.6, 8.6)
                ctx.lineTo(9, 19.2)
                ctx.closePath()
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(13, 6.8)
                ctx.lineTo(17.2, 11)
                ctx.stroke()
            } else if (n === "image") {
                rr(ctx, 2.5, 4, 19, 16, 3)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(8.6, 9.4, 1.7, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.moveTo(4.5, 17.5)
                ctx.lineTo(9.5, 12.5)
                ctx.lineTo(13, 16)
                ctx.lineTo(16, 13)
                ctx.lineTo(19.5, 16.5)
                ctx.stroke()
            } else if (n === "widgets") {
                rr(ctx, 3, 3, 8, 8, 2)
                ctx.stroke()
                rr(ctx, 13, 3, 8, 8, 2)
                ctx.stroke()
                rr(ctx, 3, 13, 8, 8, 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(17, 13.5)
                ctx.lineTo(17, 20.5)
                ctx.moveTo(13.5, 17)
                ctx.lineTo(20.5, 17)
                ctx.stroke()
            } else if (n === "info") {
                ctx.beginPath()
                ctx.arc(12, 12, 9, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 7.8, 1.15, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.moveTo(12, 11)
                ctx.lineTo(12, 16.5)
                ctx.stroke()
            } else if (n === "key") {
                ctx.beginPath()
                ctx.arc(8.5, 12, 3.8, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(12.3, 12)
                ctx.lineTo(21, 12)
                ctx.moveTo(18.2, 12)
                ctx.lineTo(18.2, 15.2)
                ctx.moveTo(21, 12)
                ctx.lineTo(21, 14.4)
                ctx.stroke()
            } else if (n === "thermometer") {
                ctx.beginPath()
                ctx.arc(12, 17.5, 3.6, 0, Math.PI * 2)
                ctx.stroke()
                rr(ctx, 10, 4, 4, 11, 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(12, 14)
                ctx.lineTo(12, 7.5)
                ctx.stroke()
            } else if (n === "cpu") {
                rr(ctx, 6, 6, 12, 12, 2.4)
                ctx.stroke()
                rr(ctx, 9.5, 9.5, 5, 5, 1)
                ctx.stroke()
                for (var p = 0; p < 3; p++) {
                    var off = 8.5 + p * 3.5
                    ctx.beginPath()
                    ctx.moveTo(off, 2.8)
                    ctx.lineTo(off, 6)
                    ctx.moveTo(off, 18)
                    ctx.lineTo(off, 21.2)
                    ctx.moveTo(2.8, off)
                    ctx.lineTo(6, off)
                    ctx.moveTo(18, off)
                    ctx.lineTo(21.2, off)
                    ctx.stroke()
                }
            } else if (n === "server") {
                rr(ctx, 3, 3.5, 18, 7, 2)
                ctx.stroke()
                rr(ctx, 3, 13.5, 18, 7, 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(7, 7, 1, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(7, 17, 1, 0, Math.PI * 2)
                ctx.fill()
            } else if (n === "usb") {
                rr(ctx, 4, 6, 16, 13, 2.6)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(10, 6)
                ctx.lineTo(10, 3.5)
                ctx.lineTo(14, 3.5)
                ctx.lineTo(14, 6)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 12.5, 2.4, 0, Math.PI * 2)
                ctx.stroke()
            } else if (n === "stop") {
                rr(ctx, 7, 7, 10, 10, 2)
                ctx.fill()
            } else if (n === "play") {
                ctx.beginPath()
                ctx.moveTo(8, 4.5)
                ctx.lineTo(19.5, 12)
                ctx.lineTo(8, 19.5)
                ctx.closePath()
                ctx.fill()
            } else if (n === "leaf") {
                ctx.beginPath()
                ctx.moveTo(5, 19)
                ctx.bezierCurveTo(5, 8, 12, 4, 20, 4)
                ctx.bezierCurveTo(20, 14, 14, 20, 5, 19)
                ctx.closePath()
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(5, 19)
                ctx.lineTo(14, 10)
                ctx.stroke()
            } else if (n === "check") {
                ctx.beginPath()
                ctx.moveTo(4.5, 12.6)
                ctx.lineTo(9.4, 17.5)
                ctx.lineTo(19.5, 6.5)
                ctx.stroke()
            } else if (n === "speaker") {
                ctx.beginPath()
                ctx.moveTo(3.5, 9.5)
                ctx.lineTo(7, 9.5)
                ctx.lineTo(11.5, 5)
                ctx.lineTo(11.5, 19)
                ctx.lineTo(7, 14.5)
                ctx.lineTo(3.5, 14.5)
                ctx.closePath()
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(13.5, 12, 4.2, -Math.PI * 0.38, Math.PI * 0.38)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(13.5, 12, 7.6, -Math.PI * 0.4, Math.PI * 0.4)
                ctx.stroke()
            } else if (n === "hotspot") {
                ctx.beginPath()
                ctx.arc(12, 12, 2.4, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(12, 12, 6.4, -Math.PI * 0.28, Math.PI * 0.28)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 12, 6.4, Math.PI * 0.72, Math.PI * 1.28)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 12, 10.4, -Math.PI * 0.26, Math.PI * 0.26)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(12, 12, 10.4, Math.PI * 0.74, Math.PI * 1.26)
                ctx.stroke()
            } else if (n === "moon") {
                ctx.beginPath()
                ctx.arc(12.6, 12, 8.4, Math.PI * 0.35, Math.PI * 1.65)
                ctx.arc(9.4, 9.2, 7.2, Math.PI * 1.2, Math.PI * 0.05, true)
                ctx.closePath()
                ctx.stroke()
            } else if (n === "shield") {
                ctx.beginPath()
                ctx.moveTo(12, 3)
                ctx.lineTo(19.8, 6.2)
                ctx.lineTo(19.8, 12.2)
                ctx.bezierCurveTo(19.8, 17, 16.2, 19.8, 12, 21)
                ctx.bezierCurveTo(7.8, 19.8, 4.2, 17, 4.2, 12.2)
                ctx.lineTo(4.2, 6.2)
                ctx.closePath()
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(8.8, 12.2)
                ctx.lineTo(11.4, 14.8)
                ctx.lineTo(15.6, 9.6)
                ctx.stroke()
            } else {
                ctx.beginPath()
                ctx.arc(12, 12, 8.5, 0, Math.PI * 2)
                ctx.stroke()
            }
            ctx.restore()
        }

        Connections {
            target: icon
            function onColorChanged() { canvas.requestPaint() }
            function onNameChanged() { canvas.requestPaint() }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
    }
}
