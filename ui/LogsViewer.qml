import QtQuick

// Developer console: filtered log stream, export and screenshot shortcuts.
ModalSheet {
    id: logs
    title: "Registros do sistema"
    subtitle: "Últimos eventos do ArchyOS"
    maxHeight: 440

    property var lines: []
    property string filter: ""
    property string feedback: ""

    function textOf(value) {
        if (typeof value === "object" && value !== null)
            return String(value.line || value.text || value.message || value.time || "")
        return String(value || "")
    }

    function refresh() {
        var source = []
        if (typeof sys.logs === "function") {
            var raw = sys.logs(logs.filter === "" ? "{}" : '{"query":"' + logs.filter.replace(/"/g, "'") + '"}')
            source = raw || []
        }
        var out = []
        for (var i = source.length - 1; i >= 0 && out.length < 120; i--) {
            var line = textOf(source[i])
            if (line !== "" && (logs.filter === "" || line.toLowerCase().indexOf(logs.filter.toLowerCase()) >= 0))
                out.push(line)
        }
        logs.lines = out
    }

    function exportLogs() {
        if (typeof sys.exportLogs !== "function") {
            logs.feedback = "Exportação indisponível nesta versão do sistema."
            return
        }
        var path = sys.exportLogs()
        logs.feedback = path ? "Exportado para " + path : "Exportação concluída."
    }

    onOpenChanged: if (logs.open) logs.refresh()
    onFilterChanged: if (logs.open) logs.refresh()

    Column {
        anchors.fill: parent
        spacing: 8

        Rectangle {
            width: parent.width
            height: 44
            radius: theme.radius
            color: theme.fill

            TextInput {
                id: filterField
                objectName: "logFilter"
                x: 12
                width: parent.width - 24
                height: 44
                text: logs.filter
                color: theme.text
                font.pixelSize: 12
                onTextChanged: logs.filter = text
                onActiveFocusChanged: if (activeFocus) logs.inputFocus(filterField)
                Accessible.name: "Filtrar registros"
            }
        }

        Flickable {
            id: stream
            width: parent.width
            height: parent.height - 104
            contentWidth: width
            contentHeight: streamColumn.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: streamColumn
                width: parent.width
                spacing: 2

                Repeater {
                    model: logs.lines

                    delegate: Rectangle {
                        width: streamColumn.width
                        height: 28
                        radius: theme.radius
                        color: index % 2 === 0 ? Qt.rgba(1, 1, 1, 0.03) : "transparent"

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 8
                            width: parent.width - 16
                            text: modelData
                            color: theme.subtext
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }
                }

                Item {
                    visible: logs.lines.length === 0
                    width: streamColumn.width
                    height: 60
                    Text {
                        anchors.centerIn: parent
                        text: "Nenhum registro para este filtro"
                        color: theme.outline
                        font.pixelSize: 11
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 44
            radius: theme.radius
            color: theme.blue

            Text {
                anchors.centerIn: parent
                text: "Exportar registros"
                color: "#FFFFFF"
                font.pixelSize: 12
                font.bold: true
            }
            MouseArea {
                anchors.fill: parent
                onClicked: logs.exportLogs()
                Accessible.name: "Exportar registros"
                Accessible.role: Accessible.Button
                activeFocusOnTab: logs.open
            }
        }
    }
}
