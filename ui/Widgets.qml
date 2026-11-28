import QtQuick

// Compact widget strip for the home screen.  Data comes from sys.widgetData()
// when available; sensible fallbacks keep the strip useful on older backends.
Item {
    id: strip
    height: 52

    property bool enabled: typeof sys.widgetsEnabled !== "undefined" ? sys.widgetsEnabled : true
    property var data: (typeof sys.widgetData === "function") ? (sys.widgetData() || []) : []

    signal openRequested(string target)

    function labelOf(value) {
        if (typeof value === "object" && value !== null)
            return String(value.label || value.name || value.title || "Info")
        return String(value || "Info")
    }

    function valueOf(value) {
        if (typeof value === "object" && value !== null) {
            if (value.value !== undefined && value.value !== null)
                return String(value.value)
            if (value.count !== undefined && value.count !== null)
                return String(value.count)
            if (value.detail !== undefined && value.detail !== null)
                return String(value.detail)
            return ""
        }
        return String(value || "")
    }

    function glyphOf(value, fallback) {
        if (typeof value === "object" && value !== null && value.glyph)
            return String(value.glyph)
        return fallback
    }

    function targetOf(value) {
        if (typeof value === "object" && value !== null)
            return String(value.target || value.id || "monitor")
        return "monitor"
    }

    function fallbackItems() {
        return [
            { label: "Bateria", value: (typeof sys.battery !== "undefined" ? sys.battery : "--") + "%", glyph: "bolt", target: "energy" },
            { label: "CPU", value: Math.round(sys.cpu || 0) + "%", glyph: "monitor", target: "monitor" },
            { label: "Avisos", value: String((typeof sys.notifications !== "undefined" && sys.notifications) ? sys.notifications.length : 0), glyph: "info", target: "settings" }
        ]
    }

    readonly property var items: strip.data.length > 0 ? strip.data : strip.fallbackItems()

    visible: strip.enabled && strip.height > 0

    Row {
        x: 16
        y: 0
        width: strip.width - 32
        spacing: 6

        Repeater {
            model: strip.items

            delegate: Rectangle {
                width: (strip.width - 44) / 3
                height: 48
                radius: theme.radius
                color: Qt.rgba(0.13, 0.13, 0.14, 0.88)
                border.width: 1
                border.color: theme.border

                Row {
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Rectangle {
                        width: 26
                        height: 26
                        radius: theme.radius
                        color: theme.press

                        Icon {
                            anchors.centerIn: parent
                            name: strip.glyphOf(modelData, "info")
                            size: 13
                            color: theme.accent
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0

                        Text {
                            text: strip.valueOf(modelData)
                            color: theme.text
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Text {
                            text: strip.labelOf(modelData)
                            color: theme.outline
                            font.pixelSize: 9
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: strip.openRequested(strip.targetOf(modelData))
                    Accessible.name: strip.labelOf(modelData)
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                }
            }
        }
    }
}
