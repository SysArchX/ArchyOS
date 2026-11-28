import QtQuick

// Gesture layer for the 3.5" resistive XPT2046 digitizer.
// The stylus is PASSIVE and has NO button: only tip contact is reported.
// A GPIO button is used only when the backend explicitly exposes one.
Item {
    id: pen
    anchors.fill: parent

    property bool enabledGestures: typeof sys.penGesturesEnabled !== "undefined"
        ? !!sys.penGesturesEnabled : false
    // External GPIO button, never a button on the stylus itself.
    property bool gpioButtonAvailable: typeof sys.penButtonAvailable !== "undefined"
        ? !!sys.penButtonAvailable : false

    readonly property int threshold: 26
    readonly property int longPressMs: 480
    readonly property int doubleTapMs: 340

    property real startX: 0
    property real startY: 0
    property real lastX: 0
    property real lastY: 0
    property real lastTapAt: 0
    property real lastTapX: -100
    property real lastTapY: -100
    property bool armed: false
    property bool dragging: false
    property bool longFired: false

    signal gesture(string name)
    signal backRequested()
    signal contextMenuRequested(real x, real y)

    function emitGesture(name, x1, y1, x2, y2) {
        if (typeof sys.penGesture === "function")
            sys.penGesture(name, x1, y1, x2, y2)
        pen.gesture(name)
        if (name === "doubleTap" || name === "edgeSwipe")
            pen.backRequested()
        if (name === "longPress")
            pen.contextMenuRequested(x2, y2)
    }

    function distance(x1, y1, x2, y2) {
        var dx = x2 - x1
        var dy = y2 - y1
        return Math.sqrt(dx * dx + dy * dy)
    }

    Timer {
        id: longTimer
        interval: pen.longPressMs
        repeat: false
        onTriggered: {
            if (pen.armed && !pen.dragging && !pen.longFired) {
                pen.longFired = true
                pen.emitGesture("longPress", pen.startX, pen.startY, pen.startX, pen.startY)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: pen.enabledGestures
        z: 10

        onPressed: (mouse) => {
            pen.startX = mouse.x
            pen.startY = mouse.y
            pen.lastX = mouse.x
            pen.lastY = mouse.y
            pen.armed = true
            pen.dragging = false
            pen.longFired = false
            longTimer.restart()
            mouse.accepted = true
        }

        onPositionChanged: (mouse) => {
            if (!pen.armed)
                return
            var moved = pen.distance(pen.startX, pen.startY, mouse.x, mouse.y)
            if (!pen.dragging && moved > pen.threshold) {
                pen.dragging = true
                longTimer.stop()
            }
            if (pen.dragging && pen.distance(pen.lastX, pen.lastY, mouse.x, mouse.y) > 5) {
                pen.lastX = mouse.x
                pen.lastY = mouse.y
                pen.emitGesture("drag", pen.startX, pen.startY, mouse.x, mouse.y)
            }
        }

        onReleased: (mouse) => {
            if (!pen.armed)
                return
            longTimer.stop()
            pen.armed = false

            if (pen.longFired)
                return

            var dx = mouse.x - pen.startX
            var dy = mouse.y - pen.startY
            var moved = pen.distance(pen.startX, pen.startY, mouse.x, mouse.y)

            if (pen.dragging) {
                pen.emitGesture("drag", pen.startX, pen.startY, mouse.x, mouse.y)
                return
            }

            if (dx > pen.threshold && pen.startX < 18) {
                pen.emitGesture("edgeSwipe", pen.startX, pen.startY, mouse.x, mouse.y)
                return
            }

            if (moved < 18) {
                var now = Date.now()
                var near = pen.distance(pen.lastTapX, pen.lastTapY, mouse.x, mouse.y) < 22
                if (now - pen.lastTapAt < pen.doubleTapMs && near) {
                    pen.lastTapAt = 0
                    pen.emitGesture("doubleTap", pen.startX, pen.startY, mouse.x, mouse.y)
                } else {
                    pen.lastTapAt = now
                    pen.lastTapX = mouse.x
                    pen.lastTapY = mouse.y
                    pen.emitGesture("tap", pen.startX, pen.startY, mouse.x, mouse.y)
                }
            }
        }

        onCanceled: {
            longTimer.stop()
            pen.armed = false
            pen.dragging = false
        }
    }
}
