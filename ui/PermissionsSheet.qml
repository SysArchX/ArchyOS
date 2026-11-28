import QtQuick

// Reusable estilo Archy OS sheet that explains the capabilities declared by an app
// manifest and shows the current grant state from sys.appPermission().
Item {
    id: sheet

    property bool open: false
    property string appId: ""
    property string appName: ""
    property var capabilities: []

    readonly property int animMs: sys.ecoMode ? 90 : 160

    signal dismissed()

    function close() {
        sheet.open = false
        sheet.dismissed()
    }

    function labelOf(value) {
        if (typeof value === "object" && value !== null)
            return String(value.name || value.id || value.capability || value.permission || "")
        return String(value || "")
    }

    function normalize(value) {
        var raw = value
        if (typeof raw === "string" && raw !== "")
            raw = raw.split(/[ ,;]+/)
        if (!raw || typeof raw.length !== "number")
            return []
        var out = []
        for (var i = 0; i < raw.length; i++) {
            var label = labelOf(raw[i])
            if (label !== "" && out.indexOf(label) < 0)
                out.push(label)
        }
        return out
    }

    function granted(capability) {
        if (typeof sys.appPermission !== "function" || sheet.appId === "")
            return false
        return !!sys.appPermission(sheet.appId, capability)
    }

    function infoOf(capability) {
        var key = String(capability || "").toLowerCase()
        if (key.indexOf("wifi") >= 0 || key.indexOf("network") >= 0 || key.indexOf("internet") >= 0)
            return { glyph: "wifi", text: "Acesso à rede e ao Wi-Fi" }
        if (key.indexOf("bluetooth") >= 0)
            return { glyph: "bluetooth", text: "Parear e usar dispositivos Bluetooth" }
        if (key.indexOf("location") >= 0 || key.indexOf("gps") >= 0)
            return { glyph: "search", text: "Localização aproximada do dispositivo" }
        if (key.indexOf("camera") >= 0)
            return { glyph: "image", text: "Capturar imagens pela câmera" }
        if (key.indexOf("microphone") >= 0 || key.indexOf("audio") >= 0)
            return { glyph: "speaker", text: "Gravar áudio do microfone" }
        if (key.indexOf("file") >= 0 || key.indexOf("storage") >= 0 || key.indexOf("sd") >= 0)
            return { glyph: "files", text: "Ler e gravar arquivos permitidos" }
        if (key.indexOf("terminal") >= 0 || key.indexOf("shell") >= 0 || key.indexOf("command") >= 0)
            return { glyph: "terminal", text: "Executar comandos da lista permitida" }
        if (key.indexOf("cloud") >= 0 || key.indexOf("backup") >= 0)
            return { glyph: "cloud", text: "Sincronizar dados com a VPS" }
        if (key.indexOf("vault") >= 0 || key.indexOf("secret") >= 0 || key.indexOf("credential") >= 0)
            return { glyph: "key", text: "Ler credenciais guardadas no cofre" }
        if (key.indexOf("notification") >= 0)
            return { glyph: "info", text: "Mostrar notificações do sistema" }
        if (key.indexOf("system") >= 0 || key.indexOf("power") >= 0 || key.indexOf("admin") >= 0)
            return { glyph: "settings", text: "Alterar configurações do sistema" }
        if (key.indexOf("launch") >= 0 || key.indexOf("app") >= 0)
            return { glyph: "apps", text: "Abrir outros apps instalados" }
        return { glyph: "shield", text: "Capacidade declarada pelo app" }
    }

    visible: opacity > 0.01
    opacity: sheet.open ? 1 : 0

    Behavior on opacity {
        NumberAnimation { duration: sheet.animMs; easing.type: Easing.OutCubic }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.58)

        MouseArea {
            anchors.fill: parent
            onClicked: sheet.close()
        }
    }

    Rectangle {
        id: card
        width: sheet.width - 32
        height: Math.min(400, sheet.height - 64)
        radius: theme.radius
        anchors.centerIn: parent
        color: Qt.rgba(0.17, 0.17, 0.18, 0.99)
        border.width: 1
        border.color: theme.border

        Column {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            Row {
                width: parent.width
                height: 34
                spacing: 8

                Column {
                    width: parent.width - 44
                    spacing: 1

                    Text {
                        width: parent.width
                        text: sheet.appName !== "" ? sheet.appName : "Permissões"
                        color: theme.text
                        font.pixelSize: 15
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Text {
                        text: "Permissões declaradas"
                        color: theme.outline
                        font.pixelSize: 11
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
                        font.pixelSize: 15
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sheet.close()
                        Accessible.name: "Fechar permissões"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: sheet.open
                    }
                }
            }

            Flickable {
                id: list
                width: parent.width
                height: card.height - 118
                contentWidth: width
                contentHeight: rows.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: rows
                    width: parent.width
                    spacing: 0

                    Repeater {
                        model: sheet.normalize(sheet.capabilities)

                        delegate: Item {
                            width: rows.width
                            height: 58

                            Rectangle {
                                x: 0
                                y: 3
                                width: 30
                                height: 30
                                radius: theme.radius
                                color: sheet.granted(labelOf(modelData)) ? theme.green : theme.orange

                                Icon {
                                    anchors.centerIn: parent
                                    name: sheet.infoOf(labelOf(modelData)).glyph
                                    size: 16
                                    color: "#FFFFFF"
                                }
                            }

                            Column {
                                x: 40
                                y: 3
                                width: parent.width - 110
                                spacing: 2

                                Text {
                                    width: parent.width
                                    text: labelOf(modelData)
                                    color: theme.text
                                    font.pixelSize: 12
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: sheet.infoOf(labelOf(modelData)).text
                                    color: theme.subtext
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 64
                                height: 26
                                radius: theme.radius
                                color: sheet.granted(labelOf(modelData))
                                    ? Qt.rgba(0.27, 0.85, 0.53, 0.16)
                                    : Qt.rgba(1, 0.62, 0.25, 0.14)

                                Text {
                                    anchors.centerIn: parent
                                    text: sheet.granted(labelOf(modelData)) ? "Ativa" : "Negada"
                                    color: sheet.granted(labelOf(modelData)) ? theme.green : theme.orange
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                            }

                            Rectangle {
                                visible: index < sheet.normalize(sheet.capabilities).length - 1
                                anchors.bottom: parent.bottom
                                x: 40
                                width: parent.width - 40
                                height: 1
                                color: theme.separator
                                opacity: 0.45
                            }
                        }
                    }

                    Item {
                        width: rows.width
                        height: 44
                        visible: sheet.normalize(sheet.capabilities).length === 0

                        Text {
                            anchors.centerIn: parent
                            text: "Este app não declara permissões especiais."
                            color: theme.subtext
                            font.pixelSize: 11
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.accent

                Text {
                    anchors.centerIn: parent
                    text: "Entendi"
                    color: "#FFFFFF"
                    font.pixelSize: 13
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: sheet.close()
                    Accessible.name: "Entendi"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: sheet.open
                    Keys.onReturnPressed: sheet.close()
                }
            }
        }
    }
}
