import QtQuick

// Lightweight line chart used by the Monitor app (Canvas, no shaders).
Item {
    id: chart

    property var values: []
    property real minValue: 0
    property real maxValue: 100
    property color lineColor: theme.primary
    property real lineWidth: 1.6

    onValuesChanged: canvas.requestPaint()
    onLineColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var data = chart.values
            if (!data || data.length < 2 || width < 4 || height < 4)
                return

            var pad = 3
            var lo = chart.minValue
            var hi = chart.maxValue
            if (hi <= lo)
                hi = lo + 1

            function px(i) {
                return pad + i * (width - pad * 2) / (data.length - 1)
            }
            function py(v) {
                var clamped = Math.max(lo, Math.min(hi, v))
                return height - pad - (clamped - lo) / (hi - lo) * (height - pad * 2)
            }

            function trace() {
                ctx.beginPath()
                ctx.moveTo(px(0), py(data[0]))
                for (var i = 1; i < data.length; i++)
                    ctx.lineTo(px(i), py(data[i]))
            }

            trace()
            ctx.lineTo(px(data.length - 1), height - pad)
            ctx.lineTo(px(0), height - pad)
            ctx.closePath()
            ctx.globalAlpha = 0.14
            ctx.fillStyle = chart.lineColor
            ctx.fill()
            ctx.globalAlpha = 1

            trace()
            ctx.strokeStyle = chart.lineColor
            ctx.lineWidth = chart.lineWidth
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.stroke()

            var last = py(data[data.length - 1])
            ctx.beginPath()
            ctx.arc(px(data.length - 1), last, 2.2, 0, Math.PI * 2)
            ctx.fillStyle = chart.lineColor
            ctx.fill()
        }
    }
}
