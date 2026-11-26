import QtQuick
import "../ui"

// iOS 18 Settings: large title, device header and grouped pages.
Item {
    id: settings
    objectName: "settingsApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property string section: ""
    property int pinLength: 4
    property string pinDraft: ""
    property string pendingSsid: ""
    property bool passwordSheet: false

    function goBack() {
        if (passwordSheet) {
            passwordSheet = false
            settings.dismissKeyboard()
            return
        }
        if (section !== "")
            section = ""
        else
            settings.backRequested()
    }

    function sectionTitle() {
        if (section === "wifi") return "Wi-Fi"
        if (section === "bluetooth") return "Bluetooth"
        if (section === "display") return "Áudio e Brilho"
        if (section === "wallpaper") return "Papel de Parede"
        if (section === "background") return "Apps em Segundo Plano"
        if (section === "security") return "Senha / Código"
        if (section === "about") return "Geral"
        return "Ajustes"
    }

    function savePin() {
        if (sys.setCredential("pin", settings.pinDraft)) {
            settings.pinDraft = ""
            settings.dismissKeyboard()
        }
    }

    function connectPending() {
        sys.connectWifi(settings.pendingSsid, passwordField.text)
        passwordField.text = ""
        settings.passwordSheet = false
        settings.dismissKeyboard()
    }

    IOSPage {
        anchors.fill: parent
        title: settings.sectionTitle()
        largeTitle: settings.section === "" ? "Ajustes" : ""
        backLabel: settings.section === "" ? "Início" : "Voltar"
        onBackRequested: settings.goBack()

        // ------------------------------------------------------------ root
        Flickable {
            anchors.fill: parent
            visible: settings.section === ""
            contentWidth: width
            contentHeight: rootColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: rootColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: 74
                    radius: 12
                    color: theme.container

                    Rectangle {
                        x: 12
                        width: 46
                        height: 46
                        radius: 23
                        anchors.verticalCenter: parent.verticalCenter
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: theme.blue }
                            GradientStop { position: 1.0; color: theme.indigo }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "A"
                            color: "#FFFFFF"
                            font.pixelSize: 22
                            font.bold: true
                        }
                    }

                    Column {
                        x: 70
                        width: parent.width - 96
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: "ArchyOS"
                            color: theme.text
                            font.pixelSize: 15
                            font.bold: true
                        }
                        Text {
                            text: "Raspberry Pi 3B+ · " + sys.ip
                            color: theme.outline
                            font.pixelSize: 10
                            width: parent.width
                            elide: Text.ElideRight
                        }
                        Text {
                            text: "Apple-style shell · 320x480"
                            color: theme.outline
                            font.pixelSize: 9
                            opacity: 0.8
                        }
                    }

                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron-right"
                        size: 12
                        color: theme.outline
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: settings.section = "about"
                    }
                }

                IOSGroup {
                    header: "Conectividade"

                    IOSRow {
                        glyph: "wifi"
                        glyphColor: theme.blue
                        title: "Wi-Fi"
                        rightText: sys.wifiOn ? sys.ssid : "Desligado"
                        showChevron: true
                        onClicked: settings.section = "wifi"
                    }

                    IOSRow {
                        glyph: "bluetooth"
                        glyphColor: theme.blue
                        title: "Bluetooth"
                        rightText: sys.btOn ? (sys.btConnected !== "" ? sys.btConnected : "Ativado") : "Desligado"
                        showChevron: true
                        onClicked: settings.section = "bluetooth"
                    }

                    IOSRow {
                        glyph: "speaker"
                        glyphColor: theme.pink
                        title: "Áudio e Brilho"
                        rightText: sys.audioOutput
                        showChevron: true
                        divider: false
                        onClicked: settings.section = "display"
                    }
                }

                IOSGroup {
                    header: "Sistema"

                    IOSRow {
                        glyph: "image"
                        glyphColor: theme.purple
                        title: "Papel de Parede"
                        showChevron: true
                        onClicked: settings.section = "wallpaper"
                    }

                    IOSRow {
                        glyph: "apps"
                        glyphColor: theme.orange
                        title: "Apps em Segundo Plano"
                        rightText: sys.sessions.length + ""
                        showChevron: true
                        onClicked: settings.section = "background"
                    }

                    IOSRow {
                        glyph: "lock"
                        glyphColor: theme.green
                        title: "Senha / Código"
                        subtitle: sys.lockEnabled
                            ? (sys.lockMode === "pin" ? "PIN de 4 dígitos ativo" : "Senha alfanumérica ativa")
                            : "Desbloqueio por gesto"
                        showChevron: true
                        divider: false
                        onClicked: settings.section = "security"
                    }
                }

                IOSGroup {
                    header: "Geral"

                    IOSRow {
                        glyph: "info"
                        glyphColor: theme.gray
                        title: "Sobre"
                        rightText: "1.0"
                        showChevron: true
                        onClicked: settings.section = "about"
                    }

                    IOSRow {
                        glyph: "refresh"
                        glyphColor: theme.gray
                        title: "Procurar apps .desktop"
                        rightText: sys.externalApps.length + ""
                        showChevron: true
                        divider: false
                        onClicked: sys.refreshExternalApps()
                    }
                }

                Text {
                    x: 4
                    text: "ArchyOS 1.0 · " + sys.model
                    color: theme.outline
                    font.pixelSize: 9
                }
            }
        }

        // ------------------------------------------------------------ wi-fi
        Flickable {
            anchors.fill: parent
            visible: settings.section === "wifi"
            contentWidth: width
            contentHeight: wifiColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: wifiColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                IOSGroup {
                    IOSRow {
                        glyph: "wifi"
                        glyphColor: theme.blue
                        title: "Wi-Fi"
                        hasSwitch: true
                        checked: sys.wifiOn
                        divider: false
                        onToggled: sys.toggleFeature("WIFI")
                    }
                }

                IOSGroup {
                    header: "Redes"
                    footer: "Toque em uma rede para conectar. Redes abertas conectam direto."

                    Repeater {
                        model: sys.wifiNetworks

                        delegate: IOSRow {
                            glyph: modelData.secured ? "lock" : "wifi"
                            glyphColor: theme.gray
                            title: modelData.ssid
                            subtitle: modelData.signal > 70 ? "Sinal forte" : (modelData.signal > 40 ? "Sinal médio" : "Sinal fraco")
                            rightText: modelData.active ? "Conectado" : ""
                            opacity: sys.wifiOn ? 1 : 0.4
                            divider: index < sys.wifiNetworks.length - 1
                            onClicked: {
                                if (!sys.wifiOn)
                                    return
                                if (modelData.active) {
                                    sys.showToast("Já conectado a " + modelData.ssid)
                                    return
                                }
                                if (modelData.secured) {
                                    settings.pendingSsid = modelData.ssid
                                    settings.passwordSheet = true
                                } else {
                                    sys.connectWifi(modelData.ssid, "")
                                }
                            }
                        }
                    }

                    IOSRow {
                        visible: sys.wifiNetworks.length === 0
                        glyph: "search"
                        glyphColor: theme.gray
                        title: "Nenhuma rede encontrada"
                        divider: false
                        onClicked: sys.scanWifi()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 38
                    radius: 12
                    color: theme.container

                    Text {
                        anchors.centerIn: parent
                        text: "Procurar redes novamente"
                        color: theme.blue
                        font.pixelSize: 12
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            sys.scanWifi()
                            sys.showToast("Procurando redes…")
                        }
                    }
                }
            }
        }

        // -------------------------------------------------------- bluetooth
        Flickable {
            anchors.fill: parent
            visible: settings.section === "bluetooth"
            contentWidth: width
            contentHeight: btColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: btColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                IOSGroup {
                    IOSRow {
                        glyph: "bluetooth"
                        glyphColor: theme.blue
                        title: "Bluetooth"
                        hasSwitch: true
                        checked: sys.btOn
                        divider: false
                        onToggled: sys.toggleFeature("BT")
                    }
                }

                IOSGroup {
                    header: "Dispositivos"

                    Repeater {
                        model: sys.btDevices

                        delegate: IOSRow {
                            glyph: "bluetooth"
                            glyphColor: theme.gray
                            title: modelData.name
                            subtitle: modelData.connected ? "Conectado" : "Disponível"
                            rightText: modelData.connected ? "Áudio" : ""
                            opacity: sys.btOn ? 1 : 0.4
                            divider: index < sys.btDevices.length - 1
                            onClicked: sys.pairBt(modelData.name)
                        }
                    }

                    IOSRow {
                        visible: sys.btDevices.length === 0
                        glyph: "search"
                        glyphColor: theme.gray
                        title: "Nenhum dispositivo"
                        subtitle: "Ative o Bluetooth e procure"
                        divider: false
                        onClicked: sys.scanBt()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 38
                    radius: 12
                    color: theme.container
                    opacity: sys.btOn ? 1 : 0.4

                    Text {
                        anchors.centerIn: parent
                        text: "Procurar dispositivos"
                        color: theme.blue
                        font.pixelSize: 12
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sys.scanBt()
                    }
                }
            }
        }

        // ---------------------------------------------------------- display
        Flickable {
            anchors.fill: parent
            visible: settings.section === "display"
            contentWidth: width
            contentHeight: displayColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: displayColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                IOSGroup {
                    header: "Tela"

                    Item {
                        width: parent.width
                        height: 62

                        Icon {
                            x: 12
                            y: 14
                            name: "sun"
                            size: 17
                            color: theme.text
                        }

                        IOSSlider {
                            x: 42
                            y: 2
                            width: parent.width - 60
                            value: sys.brightness
                            onMoved: (v) => sys.setBrightness(v)
                        }
                        Text {
                            x: 42
                            y: 38
                            text: "Brilho " + sys.brightness + "%"
                            color: theme.outline
                            font.pixelSize: 10
                        }
                    }

                    Item {
                        width: parent.width
                        height: 62

                        Icon {
                            x: 12
                            y: 14
                            name: "speaker"
                            size: 17
                            color: theme.text
                        }

                        IOSSlider {
                            x: 42
                            y: 2
                            width: parent.width - 60
                            value: sys.volume
                            onMoved: (v) => sys.setVolume(v)
                        }
                        Text {
                            x: 42
                            y: 38
                            text: "Volume " + sys.volume + "%"
                            color: theme.outline
                            font.pixelSize: 10
                        }
                    }

                    Rectangle {
                        x: 16
                        width: parent.width - 32
                        height: 1
                        color: theme.separator
                        opacity: 0.5
                    }
                }

                IOSGroup {
                    header: "Saída de áudio"

                    Repeater {
                        model: sys.audioOutputs

                        delegate: IOSRow {
                            glyph: "speaker"
                            glyphColor: theme.pink
                            title: modelData
                            rightText: sys.audioOutput === modelData ? "✓" : ""
                            divider: index < sys.audioOutputs.length - 1
                            onClicked: sys.setAudioOutput(modelData)
                        }
                    }
                }

                IOSGroup {
                    header: "Energia"
                    footer: "O modo economia reduz animações e o intervalo de coleta do monitor."

                    IOSRow {
                        glyph: "leaf"
                        glyphColor: theme.green
                        title: "Modo economia"
                        subtitle: sys.ecoMode ? "Ativado" : "Desempenho equilibrado"
                        hasSwitch: true
                        checked: sys.ecoMode
                        divider: false
                        onToggled: sys.toggleFeature("ECO")
                    }
                }
            }
        }

        // -------------------------------------------------------- wallpaper
        Flickable {
            anchors.fill: parent
            visible: settings.section === "wallpaper"
            contentWidth: width
            contentHeight: wallColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: wallColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 12

                Grid {
                    width: parent.width
                    columns: 2
                    spacing: 12

                    Repeater {
                        model: theme.wallpapers

                        delegate: Item {
                            width: (wallColumn.width - 12) / 2
                            height: 150

                            Rectangle {
                                id: swatch
                                anchors.fill: parent
                                radius: 16
                                border.width: theme.index === index ? 2 : 1
                                border.color: theme.index === index ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.12)
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: modelData.top }
                                    GradientStop { position: 0.55; color: modelData.mid }
                                    GradientStop { position: 1.0; color: modelData.bottom }
                                }

                                Text {
                                    x: 10
                                    y: 8
                                    text: modelData.name
                                    color: "#FFFFFF"
                                    font.pixelSize: 10
                                    font.bold: true
                                }

                                Icon {
                                    visible: theme.index === index
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 8
                                    name: "check"
                                    size: 16
                                    color: "#FFFFFF"
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    theme.setPalette(index)
                                    theme.setWallpaper("gradient", String(index))
                                }
                            }
                        }
                    }
                }

                Text {
                    x: 4
                    text: "Degradês iOS 18 escuros, sem padrões ou ruído."
                    color: theme.outline
                    font.pixelSize: 9
                }
            }
        }

        // ------------------------------------------------------ background
        Flickable {
            anchors.fill: parent
            visible: settings.section === "background"
            contentWidth: width
            contentHeight: bgColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: bgColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                IOSGroup {
                    header: "Na memória"
                    footer: "Apps minimizados continuam vivos. Deslize o card para cima no App Switcher para encerrar."

                    Repeater {
                        model: sys.sessions

                        delegate: IOSRow {
                            glyph: modelData.icon
                            glyphColor: modelData.tint
                            title: modelData.name
                            subtitle: modelData.ram + " MB estimados"
                            rightText: "Fechar"
                            divider: index < sys.sessions.length - 1
                            onClicked: sys.closeApp(modelData.id)
                        }
                    }

                    IOSRow {
                        visible: sys.sessions.length === 0
                        glyph: "apps"
                        glyphColor: theme.gray
                        title: "Nenhum app em segundo plano"
                        divider: false
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 38
                    radius: 12
                    color: theme.container

                    Text {
                        anchors.centerIn: parent
                        text: "Fechar todos os apps"
                        color: theme.red
                        font.pixelSize: 12
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sys.closeAllApps()
                    }
                }
            }
        }

        // -------------------------------------------------------- security
        Flickable {
            anchors.fill: parent
            visible: settings.section === "security"
            contentWidth: width
            contentHeight: secColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: secColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                IOSGroup {
                    header: "Bloqueio"

                    IOSRow {
                        glyph: "lock"
                        glyphColor: theme.green
                        title: "Exigir credencial"
                        subtitle: sys.lockEnabled ? "Ativo" : "Deslizar para desbloquear"
                        hasSwitch: true
                        checked: sys.lockEnabled
                        divider: false
                        onToggled: sys.setLockEnabled(!sys.lockEnabled)
                    }
                }

                IOSGroup {
                    header: "PIN de 4 dígitos"
                    footer: "O PIN é guardado como hash SHA-256 no config.json."

                    Item {
                        width: parent.width
                        height: 52

                        Rectangle {
                            x: 16
                            width: parent.width - 32
                            height: 34
                            radius: 10
                            color: theme.high

                            TextInput {
                                id: pinField
                                objectName: "settingsPin"
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: TextInput.AlignVCenter
                                color: theme.text
                                font.pixelSize: 14
                                font.letterSpacing: 5
                                maximumLength: 4
                                inputMethodHints: Qt.ImhDigitsOnly
                                selectionColor: theme.blue
                                property var commit: function () { settings.savePin() }

                                onTextChanged: settings.pinDraft = text
                                onActiveFocusChanged: {
                                    if (activeFocus) {
                                        settings.section = "security"
                                        settings.inputFocus(pinField)
                                    }
                                }
                                onAccepted: settings.savePin()
                            }

                            Text {
                                visible: pinField.text === ""
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Novo PIN (4 dígitos)"
                                color: theme.outline
                                font.pixelSize: 11
                            }
                        }
                    }

                    Rectangle {
                        x: 16
                        y: 0
                        width: parent.width - 32
                        height: 34
                        radius: 10
                        color: theme.blue

                        Text {
                            anchors.centerIn: parent
                            text: "Salvar PIN"
                            color: "#FFFFFF"
                            font.pixelSize: 12
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                settings.pinDraft = pinField.text
                                settings.savePin()
                            }
                        }
                    }

                    Item { width: 1; height: 8 }
                }

                IOSGroup {
                    header: "Senha alfanumérica"

                    Item {
                        width: parent.width
                        height: 54

                        Rectangle {
                            x: 16
                            width: parent.width - 32
                            height: 34
                            radius: 10
                            color: theme.high

                            TextInput {
                                id: passwordField2
                                objectName: "settingsPassword"
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: TextInput.AlignVCenter
                                color: theme.text
                                font.pixelSize: 13
                                echoMode: TextInput.Password
                                property string draft: ""
                                selectionColor: theme.blue
                                property var commit: function () {
                                    if (sys.setCredential("password", passwordField2.text)) {
                                        passwordField2.text = ""
                                        settings.dismissKeyboard()
                                    }
                                }

                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        settings.inputFocus(passwordField2)
                                }
                                onAccepted: commit()
                            }

                            Text {
                                visible: passwordField2.text === ""
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Definir senha (mín. 4 caracteres)"
                                color: theme.outline
                                font.pixelSize: 11
                            }
                        }
                    }

                    Rectangle {
                        x: 16
                        y: 0
                        width: parent.width - 32
                        height: 34
                        radius: 10
                        color: theme.blue

                        Text {
                            anchors.centerIn: parent
                            text: "Salvar senha"
                            color: "#FFFFFF"
                            font.pixelSize: 12
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: passwordField2.commit()
                        }
                    }

                    Item { width: 1; height: 8 }
                }
            }
        }

        // ------------------------------------------------------------ about
        Flickable {
            anchors.fill: parent
            visible: settings.section === "about"
            contentWidth: width
            contentHeight: aboutColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: aboutColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                IOSGroup {
                    header: "Dispositivo"

                    Repeater {
                        model: [
                            { label: "Modelo", value: sys.model },
                            { label: "Nome", value: sys.hostname },
                            { label: "Sistema", value: sys.osVersion },
                            { label: "Kernel", value: sys.kernel },
                            { label: "Núcleos", value: sys.cores + " vCPU" },
                            { label: "Tempo ativo", value: sys.uptimeText },
                            { label: "Temperatura", value: Math.round(sys.temp) + "°C" }
                        ]

                        delegate: IOSRow {
                            title: modelData.label
                            subtitle: modelData.value
                            divider: index < 6
                        }
                    }
                }

                IOSGroup {
                    header: "Rede"

                    Repeater {
                        model: [
                            { label: "Endereço IP", value: sys.ip },
                            { label: "MAC", value: sys.mac },
                            { label: "Wi-Fi", value: sys.ssid }
                        ]

                        delegate: IOSRow {
                            title: modelData.label
                            subtitle: modelData.value
                            divider: index < 2
                        }
                    }
                }

                IOSGroup {
                    header: "Armazenamento"

                    Repeater {
                        model: sys.storages

                        delegate: IOSRow {
                            glyph: modelData.name.indexOf("USB") >= 0 ? "usb" : "files"
                            glyphColor: theme.blue
                            title: modelData.name
                            subtitle: modelData.text + " · " + Math.round(modelData.pct) + "%"
                            divider: index < sys.storages.length - 1
                        }
                    }
                }

                Text {
                    x: 4
                    text: "ArchyOS · Raspberry Pi 3B+ · 320x480"
                    color: theme.outline
                    font.pixelSize: 9
                }
            }
        }

        // ------------------------------------------------- wifi password
        Rectangle {
            visible: settings.passwordSheet
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    settings.passwordSheet = false
                    settings.dismissKeyboard()
                }
            }

            Rectangle {
                width: parent.width - 40
                height: 168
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
                        text: settings.pendingSsid
                        color: theme.text
                        font.pixelSize: 14
                        font.bold: true
                        width: parent.width
                        elide: Text.ElideRight
                    }
                    Text {
                        text: "Digite a senha da rede"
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
                            property var commit: function () { settings.connectPending() }

                            onActiveFocusChanged: {
                                if (activeFocus)
                                    settings.inputFocus(passwordField)
                            }
                            onAccepted: settings.connectPending()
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
                                    settings.passwordSheet = false
                                    settings.dismissKeyboard()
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
                                onClicked: settings.connectPending()
                            }
                        }
                    }
                }
            }
        }
    }
}
