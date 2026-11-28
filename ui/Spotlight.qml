import QtQuick

// estilo Archy OS global search overlay.  The backend owns the ranking through
// sys.spotlight(query); the local catalog is only a defensive fallback while
// that slot is landing.
Item {
    id: spotlight

    property bool open: false
    property string query: ""
    property var results: []

    readonly property int animMs: sys.ecoMode ? 90 : 170

    signal closeRequested()
    signal appRequested(string id)
    signal settingsRequested(string section)
    signal inputFocus(var field)
    signal dismissKeyboard()

    function textOf(value) {
        if (typeof value === "object" && value !== null)
            return String(value.label || value.title || value.name || value.id || "")
        return String(value || "")
    }

    function normalize(value) {
        var source = []
        if (value && typeof value.length === "number")
            source = value
        var out = []
        for (var i = 0; i < source.length; i++) {
            var item = source[i]
            var label = textOf(item)
            if (label === "")
                continue
            if (typeof item === "object" && item !== null) {
                out.push({
                    label: label,
                    kind: String(item.kind || item.type || "app"),
                    target: String(item.target || item.id || ""),
                    glyph: String(item.glyph || item.icon || "search")
                })
            } else {
                out.push({ label: label, kind: "app", target: label, glyph: "apps" })
            }
        }
        return out
    }

    function fallback() {
        var needle = spotlight.query.toLowerCase()
        var out = []
        var catalog = sys.appsCatalog || []
        for (var i = 0; i < catalog.length && out.length < 8; i++) {
            var app = catalog[i]
            if (needle === "" || String(app.name || "").toLowerCase().indexOf(needle) >= 0)
                out.push({
                    label: String(app.name || app.id),
                    kind: "app",
                    target: String(app.id),
                    glyph: String(app.icon || "apps")
                })
        }
        var sections = [
            { label: "Ajustes", target: "advanced" },
            { label: "Rede e Wi-Fi", target: "wifi" },
            { label: "Modo Seguro", target: "safety" },
            { label: "Archy Cloud", target: "cloud" }
        ]
        for (var j = 0; j < sections.length && out.length < 12; j++) {
            if (needle === "" || sections[j].label.toLowerCase().indexOf(needle) >= 0)
                out.push({
                    label: sections[j].label,
                    kind: "settings",
                    target: sections[j].target,
                    glyph: "settings"
                })
        }
        return out
    }

    function search() {
        if (typeof sys.spotlight === "function") {
            var value = sys.spotlight(spotlight.query)
            var found = normalize(value)
            spotlight.results = found.length > 0 || spotlight.query !== "" ? found : fallback()
        } else {
            spotlight.results = fallback()
        }
    }

    function focusSearch() {
        Qt.callLater(function () {
            searchField.forceActiveFocus()
            searchField.cursorPosition = searchField.text.length
        })
    }

    function choose(item) {
        if (!item)
            return
        if (item.kind === "settings" || item.kind === "setting")
            spotlight.settingsRequested(item.target)
        else
            spotlight.appRequested(item.target)
        spotlight.closeRequested()
    }

    onOpenChanged: {
        if (spotlight.open) {
            spotlight.search()
            spotlight.focusSearch()
        } else {
            spotlight.dismissKeyboard()
        }
    }

    visible: opacity > 0.01
    opacity: spotlight.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: spotlight.animMs; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.62)

        MouseArea {
            anchors.fill: parent
            onClicked: spotlight.closeRequested()
            Accessible.name: "Fechar busca"
            Accessible.role: Accessible.Button
            activeFocusOnTab: spotlight.open
        }
    }

    Rectangle {
        id: card
        x: 12
        y: 26
        width: spotlight.width - 24
        height: Math.min(400, spotlight.height - 80)
        radius: theme.radius
        color: Qt.rgba(0.17, 0.17, 0.18, 0.99)
        border.width: 1
        border.color: theme.border

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Row {
                width: parent.width
                height: 44

                Rectangle {
                    width: parent.width - 52
                    height: 44
                    radius: theme.radius
                    color: theme.high

                    Icon {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: "search"
                        size: 16
                        color: theme.outline
                    }
                    TextInput {
                        id: searchField
                        objectName: "spotlightSearch"
                        x: 36
                        y: 6
                        width: parent.width - 48
                        height: 32
                        text: spotlight.query
                        color: theme.text
                        font.pixelSize: 13
                        selectionColor: theme.blue
                        onTextChanged: {
                            spotlight.query = text
                            spotlight.search()
                        }
                        onActiveFocusChanged: {
                            if (activeFocus)
                                spotlight.inputFocus(searchField)
                        }
                        Keys.onEscapePressed: spotlight.closeRequested()
                        Accessible.name: "Buscar no ArchyOS"
                    }
                    Text {
                        visible: searchField.text === ""
                        x: 36
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Buscar apps e ajustes"
                        color: theme.outline
                        font.pixelSize: 12
                    }
                }

                Rectangle {
                    width: 44
                    height: 44
                    radius: theme.radius
                    color: theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: theme.text
                        font.pixelSize: 14
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: spotlight.closeRequested()
                        Accessible.name: "Fechar busca"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: spotlight.open
                    }
                }
            }

            Flickable {
                id: resultList
                width: parent.width
                height: card.height - 86
                contentWidth: width
                contentHeight: resultColumn.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: resultColumn
                    width: parent.width
                    spacing: 4

                    Repeater {
                        model: spotlight.results

                        delegate: Rectangle {
                            width: resultColumn.width
                            height: 52
                            radius: theme.radius
                            color: resultPress.pressed ? theme.high : "transparent"

                            Rectangle {
                                x: 0
                                y: 7
                                width: 38
                                height: 38
                                radius: theme.radius
                                color: modelData.kind === "settings" ? theme.purple : theme.blue
                                Icon {
                                    anchors.centerIn: parent
                                    name: modelData.glyph
                                    size: 17
                                    color: "#FFFFFF"
                                }
                            }

                            Column {
                                x: 48
                                width: parent.width - 58
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Text {
                                    width: parent.width
                                    text: modelData.label
                                    color: theme.text
                                    font.pixelSize: 13
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: modelData.kind === "settings" ? "Ajuste · " + modelData.target : "App · " + modelData.target
                                    color: theme.outline
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                            }

                            MouseArea {
                                id: resultPress
                                anchors.fill: parent
                                onClicked: spotlight.choose(modelData)
                                Accessible.name: "Abrir " + modelData.label
                                Accessible.role: Accessible.Button
                                activeFocusOnTab: spotlight.open
                                Keys.onReturnPressed: spotlight.choose(modelData)
                            }
                        }
                    }

                    Item {
                        visible: spotlight.results.length === 0
                        width: resultColumn.width
                        height: 120

                        Column {
                            anchors.centerIn: parent
                            spacing: 6
                            Icon {
                                name: "search"
                                size: 24
                                color: theme.outline
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                            Text {
                                text: "Nenhum resultado"
                                color: theme.subtext
                                font.pixelSize: 12
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        }
                    }
                }
            }
        }
    }
}
