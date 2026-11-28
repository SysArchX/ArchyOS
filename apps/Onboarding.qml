import QtQuick
import "../ui"

// First-boot wizard.  Everything is optional: each step can be skipped and
// the final config is handed to sys.completeOnboarding() as one JSON string.
Item {
    id: wizard
    objectName: "onboardingApp"

    signal finished()
    signal skipped()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property int step: 0
    property int bottomInset: 0
    property string pendingSsid: ""
    property bool askingPassword: false
    property string pinDraft: ""
    property string pinConfirm: ""
    property string pinError: ""
    property var config: ({
        timezone: "America/Sao_Paulo",
        deviceName: typeof sys.hostname === "string" ? sys.hostname : "archyos",
        pin: "",
        cloudAuto: true,
        skipped: false
    })

    readonly property int steps: 5
    readonly property int animMs: sys.ecoMode ? 90 : 180

    function setConfig(key, value) {
        var next = wizard.config
        next[key] = value
        wizard.config = next
    }

    function complete() {
        if (typeof sys.completeOnboarding === "function") {
            var ok = sys.completeOnboarding(JSON.stringify(wizard.config))
            if (!ok) {
                if (typeof sys.showToast === "function")
                    sys.showToast("Não foi possível salvar a configuração inicial")
                return
            }
        }
        wizard.finished()
    }

    function skip() {
        setConfig("skipped", true)
        if (typeof sys.completeOnboarding === "function")
            sys.completeOnboarding(JSON.stringify({ skipped: true }))
        wizard.skipped()
    }

    function next() {
        if (wizard.step === 3 && !validatePin())
            return
        wizard.dismissKeyboard()
        if (wizard.step < wizard.steps - 1)
            wizard.step++
        else
            wizard.complete()
    }

    function previous() {
        wizard.dismissKeyboard()
        if (wizard.step > 0)
            wizard.step--
        else
            wizard.skip()
    }

    function validatePin() {
        if (wizard.pinDraft.length !== 4 || !/^[0-9]{4}$/.test(wizard.pinDraft)) {
            wizard.pinError = "Use exatamente 4 dígitos."
            return false
        }
        if (wizard.pinDraft !== wizard.pinConfirm) {
            wizard.pinError = "Os PINs não coincidem."
            return false
        }
        wizard.pinError = ""
        setConfig("pin", wizard.pinDraft)
        return true
    }

    function connectNetwork(ssid, secured) {
        if (!sys.wifiOn) {
            if (typeof sys.showToast === "function")
                sys.showToast("Ative o Wi-Fi para escolher uma rede")
            return
        }
        if (!secured) {
            sys.connectWifi(ssid, "")
            return
        }
        wizard.pendingSsid = ssid
        wizard.askingPassword = true
    }

    function connectWithPassword() {
        sys.connectWifi(wizard.pendingSsid, wifiPassword.text)
        wifiPassword.text = ""
        wizard.askingPassword = false
        wizard.dismissKeyboard()
    }

    function stepTitle() {
        if (wizard.step === 0) return "Wi-Fi"
        if (wizard.step === 1) return "Fuso horário"
        if (wizard.step === 2) return "Nome do dispositivo"
        if (wizard.step === 3) return "PIN do cofre"
        return "Archy Cloud"
    }

    function stepHint() {
        if (wizard.step === 0) return "Conecte-se para sincronizar e receber atualizações."
        if (wizard.step === 1) return "Usado no relógio e nos backups."
        if (wizard.step === 2) return "Aparece no SSH e no compartilhamento."
        if (wizard.step === 3) return "Protege notas, cofre e credenciais."
        return "Escolha se o backup automático deve ficar ativo."
    }

    onStepChanged: {
        if (wizard.step === 0 && typeof sys.scanWifi === "function")
            sys.scanWifi()
        if (wizard.step === 4 && typeof sys.cloudRefresh === "function")
            sys.cloudRefresh()
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"

        Rectangle {
            anchors.fill: parent
            opacity: 0.96
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#050507" }
                GradientStop { position: 1.0; color: "#121216" }
            }
        }
    }

    Column {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.bottomMargin: wizard.bottomInset
        spacing: 10

        // --------------------------------------------------------- header
        Item {
            width: parent.width
            height: 112

            Column {
                x: 20
                y: 20
                width: parent.width - 40
                spacing: 4

                Text {
                    text: "ArchyOS"
                    color: theme.accent
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    text: wizard.stepTitle()
                    color: theme.text
                    font.pixelSize: 24
                    font.bold: true
                }
                Text {
                    width: parent.width
                    text: wizard.stepHint()
                    color: theme.subtext
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.top: parent.top
                anchors.topMargin: 20

                Rectangle {
                    width: 64
                    height: 44
                    radius: theme.radius
                    color: theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: "Pular"
                        color: theme.blue
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: wizard.skip()
                        Accessible.name: "Pular configuração inicial"
                        Accessible.role: Accessible.Button
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                height: 4
                radius: theme.radius
                color: theme.high

                Rectangle {
                    width: parent.width * (wizard.step + 1) / wizard.steps
                    height: parent.height
                    radius: theme.radius
                    color: theme.accent
                    Behavior on width {
                        NumberAnimation { duration: wizard.animMs }
                    }
                }
            }
        }

        // ---------------------------------------------------------- steps
        Loader {
            id: stepLoader
            width: parent.width
            height: parent.height - 158
            sourceComponent: wizard.step === 0 ? wifiStep
                : wizard.step === 1 ? timezoneStep
                : wizard.step === 2 ? nameStep
                : wizard.step === 3 ? pinStep
                : cloudStep
        }

        // --------------------------------------------------------- footer
        Item {
            width: parent.width
            height: 56

            Rectangle {
                x: 20
                width: 92
                height: 44
                radius: theme.radius
                color: theme.fill

                Text {
                    anchors.centerIn: parent
                    text: wizard.step === 0 ? "Pular" : "Voltar"
                    color: theme.text
                    font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: wizard.previous()
                    Accessible.name: wizard.step === 0 ? "Pular" : "Voltar"
                    Accessible.role: Accessible.Button
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 20
                width: 132
                height: 44
                radius: theme.radius
                color: theme.accent

                Text {
                    anchors.centerIn: parent
                    text: wizard.step === wizard.steps - 1 ? "Concluir" : "Continuar"
                    color: "#FFFFFF"
                    font.pixelSize: 13
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: wizard.next()
                    Accessible.name: wizard.step === wizard.steps - 1 ? "Concluir" : "Continuar"
                    Accessible.role: Accessible.Button
                }
            }
        }
    }

    // ------------------------------------------------------------- wi-fi
    Component {
        id: wifiStep

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: wifiInner.height + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: wifiInner
                x: 16
                width: parent.width - 32
                spacing: 8

                ArchyGroup {
                    ArchyRow {
                        glyph: "wifi"
                        glyphColor: theme.blue
                        title: "Wi-Fi"
                        subtitle: sys.wifiOn ? (sys.ssid || "Procurando rede…") : "Desligado"
                        hasSwitch: true
                        checked: sys.wifiOn
                        divider: false
                        onToggled: sys.toggleFeature("WIFI")
                    }
                }

                ArchyGroup {
                    header: "Redes por perto"
                    footer: sys.wifiScanning ? "Procurando redes…" : "Toque para conectar."

                    Repeater {
                        model: sys.wifiNetworks

                        delegate: ArchyRow {
                            glyph: modelData.secured ? "lock" : "wifi"
                            glyphColor: modelData.active ? theme.blue : theme.gray
                            title: modelData.ssid
                            subtitle: modelData.active ? "Conectado" : "Disponível"
                            rightText: modelData.active ? "✓" : ""
                            divider: index < sys.wifiNetworks.length - 1
                            onClicked: wizard.connectNetwork(modelData.ssid, modelData.secured)
                        }
                    }

                    ArchyRow {
                        visible: sys.wifiNetworks.length === 0 && !sys.wifiScanning
                        glyph: "search"
                        glyphColor: theme.gray
                        title: "Nenhuma rede encontrada"
                        subtitle: "Você pode continuar sem conexão"
                        divider: false
                        onClicked: sys.scanWifi()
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
                            text: sys.wifiScanning ? "Procurando…" : "Procurar novamente"
                            color: theme.blue
                            font.pixelSize: 12
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !sys.wifiScanning
                        onClicked: sys.scanWifi()
                        Accessible.name: "Procurar redes novamente"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }

    // --------------------------------------------------------- timezone
    Component {
        id: timezoneStep

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: zoneColumn.height + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: zoneColumn
                x: 16
                width: parent.width - 32
                spacing: 8

                ArchyGroup {
                    header: "Fuso horário"

                    Repeater {
                        model: [
                            "America/Sao_Paulo",
                            "America/New_York",
                            "Europe/London",
                            "Europe/Berlin",
                            "Asia/Tokyo",
                            "UTC"
                        ]

                        delegate: ArchyRow {
                            title: modelData
                            rightText: wizard.config.timezone === modelData ? "✓" : ""
                            divider: index < 5
                            onClicked: wizard.setConfig("timezone", modelData)
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------- device name
    Component {
        id: nameStep

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: nameColumn.height + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: nameColumn
                x: 16
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "Nome do dispositivo"
                    footer: "Use letras, números e hífen. O nome é usado no SSH e no compartilhamento."

                    Item {
                        width: parent.width
                        height: 56

                        Rectangle {
                            x: 16
                            width: parent.width - 32
                            height: 44
                            radius: theme.radius
                            color: theme.high

                            TextInput {
                                id: deviceNameField
                                objectName: "onboardingDeviceName"
                                x: 12
                                y: 6
                                width: parent.width - 24
                                height: 32
                                text: wizard.config.deviceName
                                color: theme.text
                                font.pixelSize: 13
                                maximumLength: 32
                                selectionColor: theme.blue
                                onTextChanged: wizard.setConfig("deviceName", text)
                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        wizard.inputFocus(deviceNameField)
                                }
                            }
                        }
                    }
                }

                Text {
                    x: 4
                    text: "Exemplo: archyos-sala"
                    color: theme.outline
                    font.pixelSize: 11
                }
            }
        }
    }

    // ---------------------------------------------------------------- pin
    Component {
        id: pinStep

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: pinColumn.height + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: pinColumn
                x: 16
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "PIN do cofre"
                    footer: "O PIN protege o cofre e desbloqueia o ArchyOS. Guarde-o em local seguro."

                    Item {
                        width: parent.width
                        height: 56

                        Rectangle {
                            x: 16
                            width: parent.width - 32
                            height: 44
                            radius: theme.radius
                            color: theme.high

                            TextInput {
                                id: pinField
                                objectName: "onboardingPin"
                                x: 12
                                y: 6
                                width: parent.width - 24
                                height: 32
                                color: theme.text
                                font.pixelSize: 14
                                font.letterSpacing: 5
                                maximumLength: 4
                                echoMode: TextInput.Password
                                inputMethodHints: Qt.ImhDigitsOnly
                                selectionColor: theme.blue
                                onTextChanged: wizard.pinDraft = text
                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        wizard.inputFocus(pinField)
                                }
                            }
                            Text {
                                visible: pinField.text === ""
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "PIN de 4 dígitos"
                                color: theme.outline
                                font.pixelSize: 11
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: 56

                        Rectangle {
                            x: 16
                            width: parent.width - 32
                            height: 44
                            radius: theme.radius
                            color: theme.high

                            TextInput {
                                id: pinConfirmField
                                objectName: "onboardingPinConfirm"
                                x: 12
                                y: 6
                                width: parent.width - 24
                                height: 32
                                color: theme.text
                                font.pixelSize: 14
                                font.letterSpacing: 5
                                maximumLength: 4
                                echoMode: TextInput.Password
                                inputMethodHints: Qt.ImhDigitsOnly
                                selectionColor: theme.blue
                                onTextChanged: wizard.pinConfirm = text
                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        wizard.inputFocus(pinConfirmField)
                                }
                            }
                            Text {
                                visible: pinConfirmField.text === ""
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Repita o PIN"
                                color: theme.outline
                                font.pixelSize: 11
                            }
                        }
                    }
                }

                Text {
                    visible: wizard.pinError !== ""
                    width: parent.width
                    text: wizard.pinError
                    color: theme.orange
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                Text {
                    visible: wizard.pinError === ""
                    width: parent.width
                    text: "Você poderá trocar o PIN depois em Ajustes › Senha / Código."
                    color: theme.subtext
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    // -------------------------------------------------------------- cloud
    Component {
        id: cloudStep

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: cloudInner.height + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: cloudInner
                x: 16
                width: parent.width - 32
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: 86
                    radius: theme.radius
                    color: theme.container

                    Row {
                        x: 12
                        y: 21
                        spacing: 12

                        Rectangle {
                            width: 44
                            height: 44
                            radius: theme.radius
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: theme.blue }
                                GradientStop { position: 1.0; color: theme.indigo }
                            }
                            Icon { anchors.centerIn: parent; name: "cloud"; size: 21; color: "#FFFFFF" }
                        }
                        Column {
                            y: 2
                            spacing: 2

                            Text {
                                text: sys.cloudOnline ? "VPS conectada" : "VPS indisponível"
                                color: theme.text
                                font.pixelSize: 13
                                font.bold: true
                            }
                            Text {
                                text: sys.cloudLastBackup
                                color: theme.subtext
                                font.pixelSize: 11
                            }
                        }
                    }
                }

                ArchyGroup {
                    header: "Backup"

                    ArchyRow {
                        glyph: "cloud"
                        glyphColor: theme.blue
                        title: "Backup automático"
                        subtitle: "Diário quando houver Wi-Fi"
                        hasSwitch: true
                        checked: wizard.config.cloudAuto
                        divider: false
                        onToggled: {
                            wizard.setConfig("cloudAuto", !wizard.config.cloudAuto)
                            if (typeof sys.cloudSetAuto === "function")
                                sys.cloudSetAuto(wizard.config.cloudAuto)
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: sys.cloudBusy ? theme.fill : theme.blue

                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        LoadingSpinner { running: sys.cloudBusy; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: sys.cloudBusy ? "Sincronizando…" : "Fazer primeiro backup"
                            color: sys.cloudBusy ? theme.outline : "#FFFFFF"
                            font.pixelSize: 12
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !sys.cloudBusy
                        onClicked: sys.cloudBackup()
                        Accessible.name: "Fazer primeiro backup"
                        Accessible.role: Accessible.Button
                    }
                }

                Text {
                    visible: typeof sys.cloudError === "string" && sys.cloudError !== ""
                    width: parent.width
                    text: "Aviso: " + sys.cloudError
                    color: theme.orange
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: "Você pode concluir agora e ajustar o Cloud depois em Ajustes."
                    color: theme.subtext
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    // Wi-Fi password sheet kept local to the wizard; no duplicated Settings UI.
    Rectangle {
        visible: wizard.askingPassword
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.58)

        MouseArea {
            anchors.fill: parent
            onClicked: {
                wizard.askingPassword = false
                wizard.dismissKeyboard()
            }
        }

        Rectangle {
            width: parent.width - 40
            height: 200
            radius: theme.radius
            anchors.centerIn: parent
            color: Qt.rgba(0.17, 0.17, 0.18, 0.99)
            border.width: 1
            border.color: theme.border

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                Text {
                    width: parent.width
                    text: wizard.pendingSsid
                    color: theme.text
                    font.pixelSize: 14
                    font.bold: true
                    elide: Text.ElideRight
                }
                Text {
                    text: "Senha da rede"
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
                        objectName: "onboardingWifiPassword"
                        x: 12
                        y: 6
                        width: parent.width - 24
                        height: 32
                        echoMode: TextInput.Password
                        color: theme.text
                        font.pixelSize: 13
                        selectionColor: theme.blue
                        property var commit: function () { wizard.connectWithPassword() }
                        onActiveFocusChanged: {
                            if (activeFocus)
                                wizard.inputFocus(wifiPassword)
                        }
                        onAccepted: wizard.connectWithPassword()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.accent

                    Text {
                        anchors.centerIn: parent
                        text: "Conectar"
                        color: "#FFFFFF"
                        font.pixelSize: 13
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: wizard.connectWithPassword()
                        Accessible.name: "Conectar à rede"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }
}
