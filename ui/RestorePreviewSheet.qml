import QtQuick

// Selective restore preview: each entry can be toggled before applying the
// selection to the backend through sys.applySelectiveRestore(json).
ModalSheet {
    id: restore
    title: "Restaurar backup"
    subtitle: "Escolha o que deseja recuperar."
    maxHeight: 440

    property var items: []
    property var picked: ({})
    property string feedback: ""

    signal changed()

    function labelOf(value) {
        if (typeof value === "object" && value !== null)
            return String(value.label || value.name || value.id || "Item")
        return String(value || "Item")
    }

    function keyOf(value) {
        var key = typeof value === "object" && value !== null
            ? String(value.id || value.key || labelOf(value)) : labelOf(value)
        return key.replace(/"/g, "'")
    }

    function refresh() {
        var source = []
        if (typeof sys.restorePreview === "function")
            source = sys.restorePreview() || []
        else if (typeof sys.cloudBackups === "function")
            source = sys.cloudBackups() || []
        restore.items = source
        var map = {}
        for (var i = 0; i < source.length; i++)
            map[keyOf(source[i])] = true
        restore.picked = map
    }

    function toggle(key) {
        var map = {}
        for (var name in restore.picked)
            map[name] = restore.picked[name]
        map[key] = !map[key]
        restore.picked = map
    }

    function selectionJson() {
        var parts = []
        for (var name in restore.picked) {
            if (restore.picked[name])
                parts.push('"' + name + '":true')
        }
        return "{" + parts.join(",") + "}"
    }

    function apply() {
        if (typeof sys.applySelectiveRestore !== "function") {
            restore.feedback = "Recurso indisponível nesta versão do sistema."
            return
        }
        sys.applySelectiveRestore(restore.selectionJson())
        restore.feedback = "Restauração iniciada."
        restore.changed()
    }

    onOpenChanged: if (restore.open) restore.refresh()

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: contentColumn
            width: parent.width
            spacing: 6

            Repeater {
                model: restore.items

                delegate: Rectangle {
                    width: parent.width
                    height: 52
                    radius: theme.radius
                    color: theme.container

                    Rectangle {
                        x: 8
                        y: 4
                        width: 44
                        height: 44
                        radius: theme.radius
                        color: restore.picked[restore.keyOf(modelData)] ? theme.blue : theme.fill

                        Icon {
                            anchors.centerIn: parent
                            name: restore.picked[restore.keyOf(modelData)] ? "heart" : "restore"
                            size: 16
                            color: "#FFFFFF"
                        }
                    }

                    Column {
                        x: 60
                        width: parent.width - 70
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            width: parent.width
                            text: restore.labelOf(modelData)
                            color: theme.text
                            font.pixelSize: 12
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: typeof modelData === "object" && modelData !== null
                                ? String(modelData.size || modelData.date || modelData.detail || "Disponível")
                                : "Disponível no backup"
                            color: theme.outline
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: restore.toggle(restore.keyOf(modelData))
                        Accessible.name: "Selecionar " + restore.labelOf(modelData)
                        Accessible.role: Accessible.CheckBox
                        Accessible.checked: !!restore.picked[restore.keyOf(modelData)]
                        activeFocusOnTab: restore.open
                    }
                }
            }

            Item {
                visible: restore.items.length === 0
                width: parent.width
                height: 48
                Text {
                    anchors.centerIn: parent
                    text: "Nenhum item restaurável encontrado"
                    color: theme.outline
                    font.pixelSize: 11
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.blue

                Text {
                    anchors.centerIn: parent
                    text: "Restaurar seleção"
                    color: "#FFFFFF"
                    font.pixelSize: 12
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: restore.apply()
                    Accessible.name: "Aplicar restauração seletiva"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: restore.open
                }
            }

            Text {
                visible: restore.feedback !== ""
                width: parent.width
                text: restore.feedback
                color: theme.accent
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
        }
    }
}
