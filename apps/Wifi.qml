import QtQuick
import "../ui"

// iOS 18 Wi-Fi / Network: current network, radios, networks and Bluetooth.
Item {
    id: wifi
    objectName: "wifiApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property string pendingSsid: ""
    property bool passwordSheet: false

    function goBack() {
        if (wifi.passwordSheet) {
            wifi.passwordSheet = false
            wifi.dismissKeyboard()
            return
        }
        wifi.backRequested()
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
        wifi.pendingSsid = ssid
        wifi.passwordSheet = true
    }

    function connectPending() {
        sys.connectWifi(wifi.pendingSsid, passwordField.text)
        passwordField.text = ""
        wifi.passwordSheet = false
        wifi.dismissKeyboard()
    }

    IOSPage {
        anchors.fill: parent
        largeTitle: "Wi-Fi"
        backLabel: "Início"
        onBackRequested: wifi.goBack()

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

                // current network
                Rectangle {
                    width: parent.width
                    height: 74
                    radius: 14
                    color: theme.container

                    Rectangle {
                        x: 12
                        width: 42
                        height: 42
                        radius: 21
                        anchors.verticalCenter: parent.verticalCenter
                        color: sys.wifiOn ? theme.blue : theme.fill

                        Icon {
                            anchors.centerIn: parent
                            name: sys.wifiOn ? "wifi" : "signal"
                            size: 20
                            color: "#FFFFFF"
                        }
                    }

                    Column {
                        x: 66
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: sys.wifiOn ? sys.ssid : "Wi-Fi desligado"
                            color: theme.text
                            font.pixelSize: 14
                            font.bold: true
                            width: 190
                            elide: Text.ElideRight
                        }
                        Text {
                            text: sys.wifiOn ? "Conectado · " + sys.ip : "Ative para procurar redes"
                            color: theme.outline
                            font.pixelSize: 10
                        }
                        Text {
                            text: sys.mac
                            color: theme.outline
                            font.pixelSize: 8
                            opacity: 0.7
                        }
                    }
                }

                IOSGroup {
                    header: "Rádios"

                    IOSRow {
                        glyph: "wifi"
                        glyphColor: theme.blue
                        title: "Wi-Fi"
                        hasSwitch: true
                        checked: sys.wifiOn
                        onToggled: sys.toggleFeature("WIFI")
                    }

                    IOSRow {
                        glyph: "bluetooth"
                        glyphColor: theme.blue
                        title: "Bluetooth"
                        rightText: sys.btConnected
                        hasSwitch: true
                        checked: sys.btOn
                        onToggled: sys.toggleFeature("BT")
                    }

                    IOSRow {
                        glyph: "hotspot"
                        glyphColor: theme.green
                        title: "Hotspot"
                        hasSwitch: true
                        checked: sys.hotspotOn
                        onToggled: sys.toggleFeature("HOTSPOT")
                    }

                    IOSRow {
                        glyph: "terminal"
                        glyphColor: theme.indigo
                        title: "Servidor SSH"
                        subtitle: "ssh " + sys.hostname + "@" + sys.ip
                        hasSwitch: true
                        checked: sys.sshOn
                        onToggled: sys.toggleFeature("SSH")
                    }

                    IOSRow {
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

                IOSGroup {
                    header: "Redes disponíveis"

                    Repeater {
                        model: sys.wifiNetworks

                        delegate: Item {
                            width: parent.width
                            height: 50
                            opacity: sys.wifiOn ? 1 : 0.4

                            Icon {
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                name: "wifi"
                                size: 15
                                color: modelData.active ? theme.blue : theme.text
                            }

                            Column {
                                x: 38
                                width: parent.width - 110
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Text {
                                    text: modelData.ssid
                                    color: theme.text
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                                Text {
                                    text: modelData.active
                                        ? "Conectado"
                                        : (modelData.signal > 70 ? "Sinal forte" : modelData.signal > 40 ? "Sinal médio" : "Sinal fraco")
                                    color: modelData.active ? theme.blue : theme.outline
                                    font.pixelSize: 9
                                }
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Icon {
                                    visible: modelData.secured
                                    name: "lock"
                                    size: 11
                                    color: theme.outline
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Icon {
                                    name: "chevron-right"
                                    size: 11
                                    color: theme.outline
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                x: 38
                                width: parent.width - 38
                                height: 1
                                color: theme.separator
                                opacity: 0.45
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (modelData.active)
                                        sys.showToast("Já conectado a " + modelData.ssid)
                                    else
                                        wifi.connect(modelData.ssid, modelData.secured)
                                }
                            }
                        }
                    }

                    IOSRow {
                        visible: sys.wifiNetworks.length === 0
                        glyph: "search"
                        glyphColor: theme.gray
                        title: "Procurar redes"
                        divider: false
                        onClicked: sys.scanWifi()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 38
                    radius: 10
                    color: theme.container

                    Text {
                        anchors.centerIn: parent
                        text: "Procurar redes"
                        color: theme.blue
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            sys.scanWifi()
                            sys.showToast("Procurando redes…")
                        }
                    }
                }

                IOSGroup {
                    header: "Bluetooth"
                    footer: "Parear roteia o áudio automaticamente para o dispositivo."

                    Repeater {
                        model: sys.btDevices

                        delegate: IOSRow {
                            glyph: "bluetooth"
                            glyphColor: modelData.connected ? theme.blue : theme.gray
                            title: modelData.name
                            subtitle: modelData.connected ? "Conectado · áudio" : "Disponível"
                            rightText: modelData.connected ? "Ativo" : ""
                            divider: index < sys.btDevices.length - 1
                            onClicked: sys.pairBt(modelData.name)
                        }
                    }

                    IOSRow {
                        glyph: "search"
                        glyphColor: theme.gray
                        title: "Procurar dispositivos"
                        divider: false
                        onClicked: sys.scanBt()
                    }
                }
            }
        }

        // ----------------------------------------------------- password
        Rectangle {
            visible: wifi.passwordSheet
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    wifi.passwordSheet = false
                    wifi.dismissKeyboard()
                }
            }

            Rectangle {
                width: parent.width - 40
                height: 164
                radius: 20
                anchors.centerIn: parent
                color: Qt.rgba(0.17, 0.17, 0.18, 0.98)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)

                Column {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 8

                    Text {
                        text: wifi.pendingSsid
                        color: theme.text
                        font.pixelSize: 14
                        font.bold: true
                        width: parent.width
                        elide: Text.ElideRight
                    }
                    Text {
                        text: "Senha da rede"
                        color: theme.outline
                        font.pixelSize: 10
                    }

                    Rectangle {
                        width: parent.width
                        height: 36
                        radius: 9
                        color: theme.high

                        TextInput {
                            id: passwordField
                            objectName: "wifiPassword"
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            color: theme.text
                            font.pixelSize: 12
                            echoMode: TextInput.Password
                            selectionColor: theme.blue
                            property var commit: function () { wifi.connectPending() }

                            onActiveFocusChanged: {
                                if (activeFocus)
                                    wifi.inputFocus(passwordField)
                            }
                            onAccepted: wifi.connectPending()
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 8

                        Rectangle {
                            width: (parent.width - 8) / 2
                            height: 34
                            radius: 9
                            color: theme.fill

                            Text {
                                anchors.centerIn: parent
                                text: "Cancelar"
                                color: theme.text
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    wifi.passwordSheet = false
                                    wifi.dismissKeyboard()
                                }
                            }
                        }

                        Rectangle {
                            width: (parent.width - 8) / 2
                            height: 34
                            radius: 9
                            color: theme.blue

                            Text {
                                anchors.centerIn: parent
                                text: "Conectar"
                                color: "#FFFFFF"
                                font.pixelSize: 12
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: wifi.connectPending()
                            }
                        }
                    }
                }
            }
        }
    }
}
