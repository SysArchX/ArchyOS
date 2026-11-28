import QtQuick

// Shared Wi-Fi / network panel.  Both the Settings section and the standalone
// Wi-Fi app load this one component, so scanning, connection and the password
// sheet behave identically in both places.
Item {
    id: panel

    signal inputFocus(var field)
    signal dismissKeyboard()

    property string pendingSsid: ""
    property bool passwordSheet: false

    function closeSheet() {
        if (!panel.passwordSheet)
            return false
        panel.passwordSheet = false
        panel.dismissKeyboard()
        return true
    }

    function connect(ssid, secured) {
        if (!sys.wifiOn) {
            sys.showToast("Ative o Wi-Fi primeiro")
            return
        }
        if (!secured) {
            sys.connectWifi(ssid, "")
            return
        }
        panel.pendingSsid = ssid
        panel.passwordSheet = true
    }

    function connectPending() {
        sys.connectWifi(panel.pendingSsid, wifiPassword.text)
        wifiPassword.text = ""
        panel.passwordSheet = false
        panel.dismissKeyboard()
    }

    function scan() {
        sys.scanWifi()
    }

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.height + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            x: 16
            y: 4
            width: parent.width - 32
            spacing: 10

            Rectangle {
                width: parent.width
                height: 82
                radius: theme.radius
                color: theme.container

                Rectangle {
                    x: 12
                    width: 44
                    height: 44
                    radius: theme.radius
                    anchors.verticalCenter: parent.verticalCenter
                    color: sys.wifiOn ? theme.blue : theme.fill

                    Icon {
                        anchors.centerIn: parent
                        name: sys.wifiOn ? "wifi" : "signal"
                        size: 21
                        color: "#FFFFFF"
                    }
                }

                Column {
                    x: 66
                    width: parent.width - 80
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Text {
                        text: sys.wifiOn ? sys.ssid : "Wi-Fi desligado"
                        color: theme.text
                        font.pixelSize: 14
                        font.bold: true
                        width: parent.width
                        elide: Text.ElideRight
                    }
                    Text {
                        text: sys.wifiOn ? "Conectado · " + sys.ip : "Ative para procurar redes"
                        color: theme.subtext
                        font.pixelSize: 11
                        width: parent.width
                        elide: Text.ElideRight
                    }
                    Text {
                        text: sys.mac
                        color: theme.outline
                        font.pixelSize: 11
                        width: parent.width
                        elide: Text.ElideRight
                    }
                }
            }

            ArchyGroup {
                header: "Rádios"

                ArchyRow {
                    glyph: "wifi"
                    glyphColor: theme.blue
                    title: "Wi-Fi"
                    hasSwitch: true
                    checked: sys.wifiOn
                    onToggled: sys.toggleFeature("WIFI")
                }
                ArchyRow {
                    glyph: "bluetooth"
                    glyphColor: theme.blue
                    title: "Bluetooth"
                    rightText: sys.btConnected
                    hasSwitch: true
                    checked: sys.btOn
                    onToggled: sys.toggleFeature("BT")
                }
                ArchyRow {
                    glyph: "hotspot"
                    glyphColor: theme.green
                    title: "Hotspot"
                    hasSwitch: true
                    checked: sys.hotspotOn
                    onToggled: sys.toggleFeature("HOTSPOT")
                }
                ArchyRow {
                    glyph: "terminal"
                    glyphColor: theme.indigo
                    title: "Servidor SSH"
                    subtitle: "ssh " + sys.hostname + "@" + sys.ip
                    hasSwitch: true
                    checked: sys.sshOn
                    onToggled: sys.toggleFeature("SSH")
                }
                ArchyRow {
                    glyph: "share"
                    glyphColor: theme.purple
                    title: "Compartilhamento Web"
                    subtitle: sys.httpShareOn ? sys.shareUrl : "Servidor HTTP :8080"
                    hasSwitch: true
                    checked: sys.httpShareOn
                    divider: false
                    onToggled: sys.toggleFeature("HTTP")
                }
            }

            ArchyGroup {
                header: "Redes disponíveis"
                footer: sys.wifiScanning ? "Procurando redes…" : "Toque em uma rede para conectar."

                Repeater {
                    model: sys.wifiNetworks

                    delegate: ArchyRow {
                        glyph: modelData.secured ? "lock" : "wifi"
                        glyphColor: modelData.active ? theme.blue : theme.gray
                        title: modelData.ssid
                        subtitle: modelData.active
                            ? "Conectado"
                            : (modelData.signal > 70 ? "Sinal forte"
                                : modelData.signal > 40 ? "Sinal médio" : "Sinal fraco")
                        opacity: sys.wifiOn ? 1 : 0.45
                        divider: index < sys.wifiNetworks.length - 1
                        onClicked: {
                            if (modelData.active)
                                sys.showToast("Já conectado a " + modelData.ssid)
                            else
                                panel.connect(modelData.ssid, modelData.secured)
                        }
                    }
                }

                ArchyRow {
                    visible: sys.wifiNetworks.length === 0 && !sys.wifiScanning
                    glyph: "search"
                    glyphColor: theme.gray
                    title: "Nenhuma rede encontrada"
                    subtitle: "Toque para procurar novamente"
                    divider: false
                    onClicked: panel.scan()
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.container

                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    LoadingSpinner { running: sys.wifiScanning; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: sys.wifiScanning ? "Procurando redes…" : "Procurar redes novamente"
                        color: theme.blue
                        font.pixelSize: 13
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !sys.wifiScanning
                    onClicked: panel.scan()
                    Accessible.name: "Procurar redes novamente"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                    Keys.onReturnPressed: panel.scan()
                }
            }

            ArchyGroup {
                header: "Bluetooth"
                footer: "Parear roteia o áudio automaticamente para o dispositivo."

                Repeater {
                    model: sys.btDevices

                    delegate: ArchyRow {
                        glyph: "bluetooth"
                        glyphColor: modelData.connected ? theme.blue : theme.gray
                        title: modelData.name
                        subtitle: modelData.connected ? "Conectado · áudio" : "Disponível"
                        rightText: modelData.connected ? "Ativo" : ""
                        divider: index < sys.btDevices.length - 1
                        onClicked: sys.pairBt(modelData.name)
                    }
                }

                ArchyRow {
                    glyph: "search"
                    glyphColor: theme.gray
                    title: "Procurar dispositivos"
                    divider: false
                    onClicked: sys.scanBt()
                }
            }
        }
    }

    // Password sheet stays inside the shared panel so both hosts unwind it
    // through closeSheet() from their own goBack().
    Rectangle {
        visible: panel.passwordSheet
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)

        MouseArea {
            anchors.fill: parent
            onClicked: panel.closeSheet()
        }

        Rectangle {
            width: parent.width - 40
            height: 196
            radius: theme.radius
            anchors.centerIn: parent
            color: Qt.rgba(0.17, 0.17, 0.18, 0.98)
            border.width: 1
            border.color: theme.border

            Column {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 8

                Text {
                    text: panel.pendingSsid
                    color: theme.text
                    font.pixelSize: 14
                    font.bold: true
                    width: parent.width
                    elide: Text.ElideRight
                }
                Text {
                    text: "Digite a senha da rede"
                    color: theme.subtext
                    font.pixelSize: 11
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.high

                    TextInput {
                        id: wifiPassword
                        objectName: "wifiPassword"
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter
                        color: theme.text
                        font.pixelSize: 13
                        echoMode: TextInput.Password
                        selectionColor: theme.blue
                        property var commit: function () { panel.connectPending() }

                        onActiveFocusChanged: {
                            if (activeFocus)
                                panel.inputFocus(wifiPassword)
                        }
                        onAccepted: panel.connectPending()
                    }
                }

                Row {
                    width: parent.width
                    spacing: 8

                    Rectangle {
                        width: (parent.width - 8) / 2
                        height: 44
                        radius: theme.radius
                        color: theme.fill

                        Text {
                            anchors.centerIn: parent
                            text: "Cancelar"
                            color: theme.text
                            font.pixelSize: 13
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: panel.closeSheet()
                            Accessible.name: "Cancelar"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: panel.passwordSheet
                        }
                    }

                    Rectangle {
                        width: (parent.width - 8) / 2
                        height: 44
                        radius: theme.radius
                        color: theme.blue

                        Text {
                            anchors.centerIn: parent
                            text: "Conectar"
                            color: "#FFFFFF"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: panel.connectPending()
                            Accessible.name: "Conectar"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: panel.passwordSheet
                        }
                    }
                }
            }
        }
    }
}
