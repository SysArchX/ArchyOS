import QtQuick

// Small estilo Archy OS activity indicator.  Running is driven by the caller so a
// spinner never burns frames while the list is idle.
Item {
    id: spinner

    property bool running: false
    property color color: theme.accent
    property int angle: 0

    width: 20
    height: 20
    visible: running
    opacity: running ? 1 : 0

    Timer {
        interval: sys.ecoMode ? 110 : 70
        running: spinner.running && spinner.visible
        repeat: true
        onTriggered: spinner.angle = (spinner.angle + 30) % 360
    }

    Canvas {
        anchors.fill: parent
        rotation: spinner.angle

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var cx = width / 2
            var cy = height / 2
            var r = Math.min(cx, cy) - 2
            ctx.lineWidth = 2
            ctx.lineCap = "round"
            ctx.strokeStyle = spinner.color
            for (var i = 0; i < 9; i++) {
                ctx.globalAlpha = 0.12 + i * 0.095
                ctx.beginPath()
                ctx.moveTo(cx + r * Math.cos(i * 0.38), cy + r * Math.sin(i * 0.38))
                ctx.lineTo(cx + r * Math.cos(i * 0.38 + 0.16), cy + r * Math.sin(i * 0.38 + 0.16))
                ctx.stroke()
            }
            ctx.globalAlpha = 1
        }
    }

    Accessible.name: "Carregando"
    Accessible.role: Accessible.Indicator
}
