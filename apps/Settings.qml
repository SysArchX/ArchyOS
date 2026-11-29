import QtQuick
import "../ui"

// Archy OS Settings: large title, device header and lazily loaded grouped pages.
Item {
    id: settings
    objectName: "settingsApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property string section: ""
    readonly property int animMs: sys.ecoMode ? 90 : 180
    property int pinLength: 4
    property string pinDraft: ""
    property var flagOverrides: ({})
    property var calibration: []
    property var hardwareResults: []

    onSectionChanged: {
        if (section === "cloud" && typeof sys.cloudRefresh === "function")
            sys.cloudRefresh()
        if (!sectionLoader)
            return
        pageEnter.stop()
        sectionLoader.opacity = 0
        sectionLoader.scale = 0.99
        pageEnter.start()
    }

    Timer {
        id: pageEnter
        interval: Math.max(1, settings.animMs / 3)
        onTriggered: {
            if (!sectionLoader)
                return
            sectionLoader.opacity = 1
            sectionLoader.scale = 1
        }
    }

    function goBack() {
        if (updateConfirm.open) {
            updateConfirm.open = false
            return
        }
        if (uiApplyConfirm.open) {
            uiApplyConfirm.open = false
            return
        }
        if (updateAllConfirm.open) {
            updateAllConfirm.open = false
            return
        }
        if (applyAllConfirm.open) {
            applyAllConfirm.open = false
            return
        }
        if (rollbackAllConfirm.open) {
            rollbackAllConfirm.open = false
            return
        }
        if (firmwareConfirm.open) {
            firmwareConfirm.open = false
            return
        }
        if (recoverySheet.open) {
            recoverySheet.open = false
            return
        }
        if (totpSheet.open) {
            totpSheet.open = false
            return
        }
        if (restoreSheet.open) {
            restoreSheet.open = false
            return
        }
        if (logsSheet.open) {
            logsSheet.open = false
            return
        }
        var page = sectionLoader.item
        if (page && typeof page.closeSheet === "function" && page.closeSheet())
            return
        if (section !== "")
            section = ""
        else
            settings.backRequested()
    }

    function openSection(name) {
        section = name
    }

    function sectionTitle() {
        if (section === "cloud") return "Archy Cloud"
        if (section === "wifi") return "Wi-Fi"
        if (section === "bluetooth") return "Bluetooth"
        if (section === "display") return "Áudio e Brilho"
        if (section === "fonts") return "Fontes"
        if (section === "appearance") return "Aparência"
        if (section === "wallpaper") return "Papel de Parede"
        if (section === "background") return "Apps em Segundo Plano"
        if (section === "security") return "Senha / Código"
        if (section === "safety") return "Modo Seguro"
        if (section === "advanced") return "Avançado"
        if (section === "touch") return "Toque e Diagnóstico"
        if (section === "apps") return "Apps do Sistema"
        if (section === "developer") return "Desenvolvedor"
        if (section === "about") return "Geral"
        return "Ajustes"
    }

    function savePin() {
        if (typeof sys.setCredential === "function"
                && sys.setCredential("pin", settings.pinDraft)) {
            settings.pinDraft = ""
            settings.dismissKeyboard()
        }
    }

    function safeMode() {
        return typeof sys.safeMode === "boolean" && sys.safeMode
    }

    function feature(name, fallback) {
        if (settings.flagOverrides[name] !== undefined)
            return !!settings.flagOverrides[name]
        if (typeof sys.featureEnabled === "function")
            return !!sys.featureEnabled(name)
        return fallback
    }

    function setFeature(name, value) {
        var next = settings.flagOverrides
        next[name] = value
        settings.flagOverrides = next
        if (typeof sys.setFeatureFlag === "function") {
            sys.setFeatureFlag(name, value)
        } else if (typeof sys.showToast === "function") {
            sys.showToast(name + ": " + (value ? "ativado" : "desativado"))
        }
    }

    function updateState() {
        return typeof sys.updateState === "string" ? sys.updateState : "idle"
    }

    function updateInfo() {
        return (typeof sys.updateInfo === "object" && sys.updateInfo) ? sys.updateInfo : {}
    }

    function infoValue(key, fallback) {
        var info = settings.updateInfo()
        var value = info[key]
        return (value === undefined || value === null || value === "") ? fallback : String(value)
    }

    function firmwareVersion() {
        var value = (typeof sys.displayFirmware !== "undefined")
            ? sys.displayFirmware : ""
        if (value && typeof value === "object")
            value = value.version || value.current || value.installed || ""
        return String(value || "—")
    }

    function fontLabel(value) {
        if (value && typeof value === "object")
            value = value.name || value.family || value.id || ""
        return String(value || "")
    }

    function autoTheme() {
        return typeof sys.autoTheme !== "undefined" && !!sys.autoTheme
    }

    function setAutoTheme(value) {
        if (typeof sys.setAutoTheme === "function")
            sys.setAutoTheme(value)
    }

    // Palette picks go through the bridge so the automatic theme is switched
    // off at the same time; otherwise it would win on the next launch.
    function pickPalette(value) {
        if (typeof sys.choosePalette === "function")
            sys.choosePalette(value)
        theme.setPalette(value)
    }

    function confirmFirmware() {
        firmwareConfirm.titleText = "Atualizar firmware?"
        firmwareConfirm.messageText = "O display pode piscar ou reiniciar durante a atualização."
        firmwareConfirm.confirmLabel = "Atualizar"
        firmwareConfirm.confirmName = "FLASH"
        firmwareConfirm.destructive = true
        firmwareConfirm.open = true
    }

    function flashFirmware() {
        if (typeof sys.flashDisplayFirmware !== "function") {
            if (typeof sys.showToast === "function")
                sys.showToast("Recurso indisponível neste build")
            return
        }
        var ok = sys.flashDisplayFirmware()
        if (typeof sys.showToast === "function")
            sys.showToast(ok ? "Firmware do display atualizado"
                : "Não foi possível atualizar o firmware")
    }

    function updateManifestJson() {
        return JSON.stringify({
            version: settings.infoValue("version", ""),
            released: settings.infoValue("released", ""),
            sha256: settings.infoValue("sha256", ""),
            changelog: settings.infoValue("changelog", ""),
            size: settings.infoValue("size", "")
        })
    }

    function updateStateLabel() {
        var state = settings.updateState()
        if (state === "available") return "Disponível"
        if (state === "ready") return "Pronto para aplicar"
        if (state === "applying") return "Aplicando…"
        if (state === "success") return "Instalado"
        if (state === "failed") return "Falhou"
        return "Atualizado"
    }

    function canDownload() {
        var state = settings.updateState()
        return state === "idle" || state === "available" || state === "failed"
    }

    function canApply() {
        var state = settings.updateState()
        return state === "ready" || state === "available" || state === "success"
    }

    function canRollback() {
        var state = settings.updateState()
        return state === "success" || state === "ready"
    }

    function callBackend(name, args, successText, failureText) {
        if (typeof sys[name] !== "function") {
            if (typeof sys.showToast === "function")
                sys.showToast("Recurso indisponível neste build")
            return false
        }
        var ok = sys[name].apply(sys, args)
        if (typeof sys.showToast === "function")
            sys.showToast(ok ? successText : failureText)
        return !!ok
    }

    function downloadUpdate() {
        callBackend("prepareSystemUpdate", [settings.updateManifestJson()],
                    "Atualização baixada e verificada", "Não foi possível baixar a atualização")
    }

    function applyUpdate() {
        callBackend("applySystemUpdate", [],
                    "Atualização aplicada", "Não foi possível aplicar a atualização")
    }

    function rollbackUpdate() {
        callBackend("rollbackSystemUpdate", [],
                    "Atualização desfeita", "Não foi possível desfazer a atualização")
    }

    // -- lightweight UI/config channel ---------------------------------
    function uiUpdateState() {
        return typeof sys.uiUpdateState === "string" ? sys.uiUpdateState : "idle"
    }

    function uiUpdateInfo() {
        return (typeof sys.uiUpdateInfo === "object" && sys.uiUpdateInfo)
            ? sys.uiUpdateInfo : {}
    }

    function uiInfoValue(key, fallback) {
        var info = settings.uiUpdateInfo()
        var value = info[key]
        return (value === undefined || value === null || value === "")
            ? fallback : String(value)
    }

    function uiUpdateStateLabel() {
        var state = settings.uiUpdateState()
        if (state === "available") return "Disponível"
        if (state === "ready") return "Pronto para aplicar"
        if (state === "applying") return "Aplicando…"
        if (state === "success") return "Instalado"
        if (state === "failed") return "Falhou"
        return "Atualizado"
    }

    function updateSummary() {
        return "UI " + settings.uiUpdateStateLabel()
                + " · SYS " + settings.updateStateLabel()
    }

    function updateBadgeText() {
        if (settings.updateFailed()) return "Falhou"
        if (settings.hasReadyUpdate()) return "Baixado"
        if (settings.hasAvailableUpdate()) return "Disponível"
        return "Atualizado"
    }

    function updateAvailableText() {
        var found = []
        if (typeof sys.uiUpdateAvailable === "boolean" && sys.uiUpdateAvailable)
            found.push("UI " + settings.uiInfoValue("version", "?"))
        if (settings.infoValue("version", "") !== ""
                && settings.infoValue("sha256", "") !== "")
            found.push("Sistema " + settings.infoValue("version", ""))
        return found.length > 0 ? "Disponível: " + found.join(" + ")
                                : "Nenhuma atualização disponível"
    }

    function updateChangelogText() {
        var parts = []
        if (settings.uiInfoValue("changelog", "") !== "")
            parts.push(settings.uiInfoValue("changelog", ""))
        if (settings.infoValue("changelog", "") !== "")
            parts.push(settings.infoValue("changelog", ""))
        return parts.join(" | ")
    }

    function updateProgressValue(state) {
        return ({ idle: 0.05, available: 0.25, ready: 0.60,
                  applying: 0.82, success: 1, failed: 1 })[state] || 0.05
    }

    function updateProgress() {
        return Math.max(updateProgressValue(settings.uiUpdateState()),
                        updateProgressValue(settings.updateState()))
    }

    function updateFailed() {
        return settings.uiUpdateState() === "failed" || settings.updateState() === "failed"
    }

    function canApplyAny() {
        return settings.uiUpdateState() === "ready" || settings.updateState() === "ready"
    }

    function canRollbackAny() {
        return settings.canUiRollback() || settings.canRollback()
    }

    function canUiDownload() {
        var state = settings.uiUpdateState()
        return state === "idle" || state === "available" || state === "failed"
    }

    function canUiApply() {
        var state = settings.uiUpdateState()
        return state === "ready" || state === "available" || state === "success"
    }

    function canUiRollback() {
        var state = settings.uiUpdateState()
        return state === "success" || state === "ready"
    }

    function uiManifestJson() {
        if (settings.uiInfoValue("version", "") === ""
                || settings.uiInfoValue("sha256", "") === "")
            return ""
        return JSON.stringify(settings.uiUpdateInfo())
    }

    function checkUiUpdate() {
        return callBackend("checkUiUpdate", [],
                           "Verificando ArchyOS UI…", "Não foi possível verificar o ArchyOS UI")
    }

    function downloadUiUpdate() {
        var manifest = settings.uiManifestJson()
        if (manifest === "")
            return settings.checkUiUpdate()
        return callBackend("prepareUiUpdate", [manifest],
                           "ArchyOS UI baixado e verificado",
                           "Não foi possível baixar o ArchyOS UI")
    }

    function applyUiUpdate() {
        return callBackend("applyUiUpdate", [],
                           "ArchyOS UI atualizado", "Não foi possível atualizar o ArchyOS UI")
    }

    function rollbackUiUpdate() {
        return callBackend("rollbackUiUpdate", [],
                           "ArchyOS UI revertido", "Não foi possível reverter o ArchyOS UI")
    }

    function confirmUiApply() {
        uiApplyConfirm.titleText = "Aplicar ArchyOS UI?"
        uiApplyConfirm.messageText = "O ArchyOS UI e os apps serão atualizados. O ArchyOS System não reinicia."
        uiApplyConfirm.confirmLabel = "Aplicar"
        uiApplyConfirm.confirmName = "APPLY"
        uiApplyConfirm.destructive = false
        uiApplyConfirm.open = true
    }

    function uiAction(action) {
        if (action === "check") return settings.checkUiUpdate()
        if (action === "download") return settings.downloadUiUpdate()
        if (action === "apply") return settings.confirmUiApply()
        if (action === "rollback") return settings.rollbackUiUpdate()
        return false
    }

    // -- one button for every available channel ------------------------
    function hasReadyUpdate() {
        return settings.uiUpdateState() === "ready" || settings.updateState() === "ready"
    }

    function hasAvailableUpdate() {
        if (settings.hasReadyUpdate())
            return false
        if (typeof sys.uiUpdateAvailable === "boolean" && sys.uiUpdateAvailable
                && settings.uiUpdateState() !== "success")
            return true
        return settings.infoValue("version", "") !== ""
               && settings.infoValue("sha256", "") !== ""
               && settings.updateState() !== "success"
    }

    function formatUpdateSize(value) {
        var bytes = Number(value) || 0
        if (bytes >= 1073741824) return (bytes / 1073741824).toFixed(2) + " GB"
        if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + " MB"
        if (bytes >= 1024) return (bytes / 1024).toFixed(0) + " KB"
        return bytes + " B"
    }

    function updateSizeBytes() {
        var ui = Number(settings.uiInfoValue("size", "0")) || 0
        var sysSize = Number(settings.infoValue("size", "0")) || 0
        return ui + sysSize
    }

    function updateSizeText() {
        if (!settings.hasAvailableUpdate() && !settings.hasReadyUpdate())
            return ""
        var bytes = settings.updateSizeBytes()
        return bytes > 0 ? "Tamanho: " + settings.formatUpdateSize(bytes) : ""
    }

    function updateStatusText() {
        if (settings.updateFailed())
            return "Falha ao verificar a atualização"
        if (settings.hasReadyUpdate())
            return "Atualização baixada e pronta para aplicar"
        if (settings.hasAvailableUpdate())
            return "Atualização disponível · " + settings.updateAvailableText().replace("Disponível: ", "")
        return "Sistema atualizado"
    }

    function unifiedButtonLabel() {
        if (settings.hasReadyUpdate()) return "Baixado"
        if (settings.hasAvailableUpdate()) return "Baixar atualização"
        return "Verificar"
    }

    function unifiedUpdateAction() {
        if (settings.hasReadyUpdate())
            return true
        if (settings.hasAvailableUpdate())
            return settings.downloadAllUpdates()
        return settings.checkAllUpdates()
    }

    function unifiedApply() {
        return callBackend("applyPendingUpdates", [],
                           "Atualização aplicada", "Não foi possível aplicar a atualização")
    }

    function confirmApplyUpdate() {
        applyAllConfirm.titleText = "Aplicar ArchyOS Update?"
        applyAllConfirm.messageText = "ArchyOS UI e ArchyOS System serão atualizados. O sistema pode reiniciar."
        applyAllConfirm.confirmLabel = "Aplicar"
        applyAllConfirm.confirmName = "APPLY"
        applyAllConfirm.destructive = false
        applyAllConfirm.open = true
    }

    function confirmDiscardUpdate() {
        rollbackAllConfirm.titleText = "Descartar atualização?"
        rollbackAllConfirm.messageText = "A atualização baixada será removida. Nada será instalado."
        rollbackAllConfirm.confirmLabel = "Descartar"
        rollbackAllConfirm.confirmName = "DISCARD"
        rollbackAllConfirm.destructive = true
        rollbackAllConfirm.open = true
    }

    function discardPendingUpdates() {
        return callBackend("discardPendingUpdates", [],
                           "Atualização descartada", "Não foi possível descartar a atualização")
    }

    function checkAllUpdates() {
        return callBackend("checkAllUpdates", [],
                           "Verificando ArchyOS Update…",
                           "Não foi possível verificar ArchyOS Update")
    }

    function downloadAllUpdates() {
        return callBackend("downloadAllUpdates", [],
                           "Baixando ArchyOS Update…",
                           "Não foi possível baixar ArchyOS Update")
    }

    function applyAll() {
        var ok = true
        if (settings.uiUpdateState() === "ready" && typeof sys.applyUiUpdate === "function")
            ok = sys.applyUiUpdate() && ok
        if (settings.updateState() === "ready" && typeof sys.applySystemUpdate === "function")
            ok = sys.applySystemUpdate() && ok
        if (typeof sys.showToast === "function")
            sys.showToast(ok ? "ArchyOS Update aplicado" : "Falha ao aplicar ArchyOS Update")
        return ok
    }

    function rollbackAll() {
        var ok = true
        if (settings.canUiRollback() && typeof sys.rollbackUiUpdate === "function")
            ok = sys.rollbackUiUpdate() && ok
        if (settings.canRollback() && typeof sys.rollbackSystemUpdate === "function")
            ok = sys.rollbackSystemUpdate() && ok
        if (typeof sys.showToast === "function")
            sys.showToast(ok ? "ArchyOS Update revertido" : "Falha ao reverter ArchyOS Update")
        return ok
    }

    function confirmUpdateAll() {
        var action = settings.unifiedButtonLabel()
        updateAllConfirm.titleText = action + " ArchyOS Update?"
        updateAllConfirm.messageText = action === "Baixar atualização"
            ? "ArchyOS UI e ArchyOS System serão baixados e verificados. Depois você aplica ou descarta aqui mesmo."
            : "Os canais ArchyOS UI e ArchyOS System serão verificados em segundo plano."
        updateAllConfirm.confirmLabel = action
        updateAllConfirm.confirmName = "UPDATE"
        updateAllConfirm.destructive = false
        updateAllConfirm.open = true
    }

    function confirmApplyAll() {
        applyAllConfirm.titleText = "Aplicar ArchyOS Update?"
        applyAllConfirm.messageText = "O ArchyOS UI é aplicado primeiro. O ArchyOS System reinicia o aparelho."
        applyAllConfirm.confirmLabel = "Aplicar"
        applyAllConfirm.confirmName = "APPLY"
        applyAllConfirm.destructive = false
        applyAllConfirm.open = true
    }

    function confirmRollbackAll() {
        rollbackAllConfirm.titleText = "Desfazer ArchyOS Update?"
        rollbackAllConfirm.messageText = "Os canais com atualização aplicada voltam ao slot anterior."
        rollbackAllConfirm.confirmLabel = "Desfazer"
        rollbackAllConfirm.confirmName = "ROLLBACK"
        rollbackAllConfirm.destructive = true
        rollbackAllConfirm.open = true
    }

    function confirmApply() {
        updateConfirm.titleText = "Aplicar atualização?"
        updateConfirm.messageText = "O sistema será reiniciado para concluir a instalação."
        updateConfirm.confirmLabel = "Aplicar"
        updateConfirm.confirmName = "APPLY"
        updateConfirm.destructive = false
        updateConfirm.open = true
    }

    function rebootSafe() {
        callBackend("rebootSafeMode", [],
                    "Reiniciando em modo normal…", "Não foi possível sair do Modo Seguro")
    }

    // -- touch calibration and hardware diagnostics ---------------------
    function calibrationPoints() {
        if (typeof sys.calibrationPoints === "function")
            return sys.calibrationPoints() || []
        return settings.calibration
    }

    function addCalibrationPoint(x, y) {
        var point = { x: x, y: y }
        if (typeof sys.addCalibrationPoint === "function") {
            sys.addCalibrationPoint(x, y)
            settings.calibration = settings.calibrationPoints()
            return
        }
        var next = settings.calibration.slice()
        next.push(point)
        if (next.length > 4)
            next.shift()
        settings.calibration = next
    }

    function resetCalibration() {
        if (typeof sys.resetCalibration === "function")
            sys.resetCalibration()
        settings.calibration = []
    }

    function applyCalibration() {
        settings.callBackend("applyCalibration", [], "Calibração aplicada", "Não foi possível aplicar a calibração")
    }

    function hardwareTests() {
        if (typeof sys.hardwareTests === "function")
            return sys.hardwareTests() || []
        return ["display", "touch", "wifi", "audio", "storage"]
    }

    function runHardwareTest(name) {
        var result = ""
        if (typeof sys.runHardwareTest === "function")
            result = String(sys.runHardwareTest(name) || "")
        else if (typeof sys.hardwareReport === "function")
            result = JSON.stringify(sys.hardwareReport() || {})
        var map = {}
        for (var i = 0; i < settings.hardwareResults.length; i++)
            map[settings.hardwareResults[i].name] = settings.hardwareResults[i].result
        map[name] = result || "concluído"
        var out = []
        for (var key in map)
            out.push({ name: key, result: map[key] })
        settings.hardwareResults = out
    }

    function gpioButtonAvailable() {
        return typeof sys.penButtonAvailable !== "undefined" && !!sys.penButtonAvailable
    }

    function hardwareReport() {
        if (typeof sys.hardwareReport === "function")
            return sys.hardwareReport()
        return { status: settings.hardwareResults.length > 0 ? "testado" : "pendente" }
    }

    function totpCount() {
        if (typeof sys.totpAccounts !== "function")
            return 0
        var accounts = sys.totpAccounts() || []
        return accounts.length || 0
    }

    function retentionJson() {
        var raw = (typeof sys.backupRetention !== "undefined") ? sys.backupRetention : null
        if (raw && typeof raw === "object")
            return JSON.stringify(raw)
        return '{"daily":7,"weekly":4,"monthly":3}'
    }

    function setRetention(key, value) {
        var data = ({ daily: 7, weekly: 4, monthly: 3 })
        try { data = JSON.parse(settings.retentionJson()) } catch (e) { data = ({ daily: 7, weekly: 4, monthly: 3 }) }
        data[key] = value
        if (typeof sys.setBackupRetention === "function")
            sys.setBackupRetention(JSON.stringify(data))
    }

    function componentFor(name) {
        if (name === "wifi") return wifiPage
        if (name === "bluetooth") return bluetoothPage
        if (name === "display") return displayPage
        if (name === "fonts") return fontsPage
        if (name === "appearance") return appearancePage
        if (name === "wallpaper") return wallpaperPage
        if (name === "background") return backgroundPage
        if (name === "security") return securityPage
        if (name === "safety") return safetyPage
        if (name === "advanced") return advancedPage
        if (name === "touch") return touchPage
        if (name === "apps") return appsPage
        if (name === "developer") return developerPage
        if (name === "about") return aboutPage
        if (name === "cloud") return cloudPage
        return rootPage
    }

    ArchyPage {
        anchors.fill: parent
        title: settings.sectionTitle()
        kicker: settings.section === "" ? "Sistema · ArchyOS" : ""
        largeTitle: settings.section === "" ? "Ajustes" : ""
        backLabel: settings.section === "" ? "Início" : "Voltar"
        onBackRequested: settings.goBack()

        Loader {
            id: sectionLoader
            anchors.fill: parent
            sourceComponent: settings.componentFor(settings.section)
            opacity: 1
            scale: 1
            transformOrigin: Item.Center

            Behavior on opacity {
                NumberAnimation { duration: settings.animMs; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: settings.animMs; easing.type: Easing.OutCubic }
            }
        }
    }

    // ------------------------------------------------------------- root page
    Component {
        id: rootPage

        Flickable {
            anchors.fill: parent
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
                    height: 78
                    radius: theme.radius
                    color: theme.container
                    border.width: 1
                    border.color: theme.border

                    Rectangle {
                        x: 0
                        y: 10
                        width: 2
                        height: parent.height - 20
                        color: theme.primary
                        opacity: 0.85
                    }

                    Column {
                        x: 14
                        width: parent.width - 44
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3

                        Text {
                            text: "ArchyOS · Raspberry Pi 3B+"
                            color: theme.primary
                            font.pixelSize: theme.microSize
                            font.bold: true
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: theme.capsSpacing
                            width: parent.width
                            elide: Text.ElideRight
                        }
                        Text {
                            text: sys.osVersion
                            color: theme.text
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            width: parent.width
                            elide: Text.ElideRight
                        }
                        Text {
                            text: "tela 320x480 · " + sys.ip
                            color: theme.outline
                            font.pixelSize: 10
                            width: parent.width
                            elide: Text.ElideRight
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
                        Accessible.name: "Sobre o dispositivo"
                        Accessible.role: Accessible.Button
                    }
                }

                ArchyGroup {
                    header: "Direção visual"
                    footer: "Troca a paleta de todo o sistema: painéis, acento, papel de parede e ícones."

                    ArchyPalette {
                        width: parent.width
                        height: 88
                    }
                }

                Rectangle {
                    visible: settings.feature("enableCloud", true)
                    width: parent.width
                    height: 78
                    radius: theme.radius
                    color: theme.container

                    Rectangle {
                        x: 0
                        y: 10
                        width: 2
                        height: parent.height - 20
                        color: sys.cloudOnline ? theme.primary : theme.outline
                        opacity: sys.cloudOnline ? 0.9 : 0.35
                    }

                    Column {
                        x: 14
                        y: 12
                        width: parent.width - 32
                        spacing: 3

                        Text {
                            text: "Archy Cloud · Backup VPS"
                            color: theme.primary
                            font.pixelSize: theme.microSize
                            font.bold: true
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: theme.capsSpacing
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Text {
                            text: "Último backup: " + sys.cloudLastBackup
                            color: theme.outline
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Text {
                            text: sys.cloudOnline ? "VPS conectada · " + sys.cloudBytesText : "VPS indisponível no momento"
                            color: sys.cloudOnline ? theme.green : theme.orange
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: settings.section = "cloud"
                        Accessible.name: "Archy Cloud"
                        Accessible.role: Accessible.Button
                    }
                }

                ArchyGroup {
                    header: "Conectividade"

                    ArchyRow {
                        glyph: "wifi"
                        title: "Wi-Fi"
                        rightText: sys.wifiOn ? sys.ssid : "Desligado"
                        showChevron: true
                        onClicked: settings.section = "wifi"
                    }
                    ArchyRow {
                        glyph: "bluetooth"
                        title: "Bluetooth"
                        rightText: sys.btOn ? (sys.btConnected !== "" ? sys.btConnected : "Ativado") : "Desligado"
                        showChevron: true
                        onClicked: settings.section = "bluetooth"
                    }
                    ArchyRow {
                        glyph: "speaker"
                        title: "Áudio e Brilho"
                        rightText: sys.audioOutput
                        showChevron: true
                        divider: false
                        onClicked: settings.section = "display"
                    }
                }

                ArchyGroup {
                    header: "Sistema"

                    ArchyRow {
                        glyph: "image"
                        title: "Papel de Parede"
                        showChevron: true
                        onClicked: settings.section = "wallpaper"
                    }
                    ArchyRow {
                        glyph: "apps"
                        title: "Apps em Segundo Plano"
                        rightText: sys.sessions.length + ""
                        showChevron: true
                        onClicked: settings.section = "background"
                    }
                    ArchyRow {
                        glyph: "lock"
                        title: "Senha / Código"
                        subtitle: sys.lockEnabled
                            ? (sys.lockMode === "pin" ? "PIN de 4 dígitos ativo" : "Senha alfanumérica ativa")
                            : "Desbloqueio por gesto"
                        showChevron: true
                        onClicked: settings.section = "security"
                    }
                    ArchyRow {
                        glyph: "edit"
                        title: "Fontes"
                        rightText: settings.fontLabel(settings.currentFont)
                        showChevron: true
                        onClicked: settings.section = "fonts"
                    }
                    ArchyRow {
                        glyph: "sun"
                        title: "Aparência"
                        subtitle: "Tema dia/noite e movimento"
                        showChevron: true
                        divider: false
                        onClicked: settings.section = "appearance"
                    }
                }

                ArchyGroup {
                    header: "Geral"

                    ArchyRow {
                        glyph: "shield"
                        title: "Modo Seguro"
                        rightText: settings.safeMode() ? "Ativo" : ""
                        showChevron: true
                        onClicked: settings.section = "safety"
                    }
                    ArchyRow {
                        glyph: "grid"
                        title: "Toque e diagnóstico"
                        rightText: settings.calibrationPoints().length + "/4"
                        showChevron: true
                        onClicked: settings.section = "touch"
                    }
                    ArchyRow {
                        visible: settings.feature("enableStoreUpdates", true)
                                 || settings.feature("enableUiUpdates", true)
                        glyph: "refresh"
                        title: "ArchyOS Update"
                        rightText: settings.unifiedButtonLabel()
                        showChevron: true
                        onClicked: settings.section = "advanced"
                    }
                    ArchyRow {
                        glyph: "info"
                        title: "Sobre"
                        subtitle: "Versão, hardware e licenças"
                        showChevron: true
                        onClicked: settings.section = "about"
                    }
                    ArchyRow {
                        glyph: "settings"
                        title: "Avançado"
                        subtitle: "Flags, atualizações e recursos experimentais"
                        showChevron: true
                        onClicked: settings.section = "advanced"
                    }
                    ArchyRow {
                        glyph: "grid"
                        title: "Apps do Sistema"
                        subtitle: "Apps .desktop do Arch, com o ícone de cada um"
                        rightText: sys.externalApps.length + ""
                        showChevron: true
                        divider: false
                        onClicked: settings.section = "apps"
                    }
                }

                Text {
                    x: 4
                    width: parent.width - 8
                    text: sys.osVersion + " · " + sys.model
                    color: theme.outline
                    font.pixelSize: 10
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.5
                    elide: Text.ElideRight
                }
            }
        }
    }

    // -------------------------------------------------------------- wi-fi
    Component {
        id: wifiPage

        WifiPanel {
            anchors.fill: parent
            onInputFocus: (field) => settings.inputFocus(field)
            onDismissKeyboard: settings.dismissKeyboard()
        }
    }

    // ---------------------------------------------------------- bluetooth
    Component {
        id: bluetoothPage

        Flickable {
            anchors.fill: parent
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

                ArchyGroup {
                    ArchyRow {
                        glyph: "bluetooth"
                        title: "Bluetooth"
                        hasSwitch: true
                        checked: sys.btOn
                        divider: false
                        onToggled: sys.toggleFeature("BT")
                    }
                }

                ArchyGroup {
                    header: "Dispositivos"

                    Repeater {
                        model: sys.btDevices

                        delegate: ArchyRow {
                            glyph: "bluetooth"
                            title: modelData.name
                            subtitle: modelData.connected ? "Conectado" : "Disponível"
                            rightText: modelData.connected ? "Áudio" : ""
                            opacity: sys.btOn ? 1 : 0.4
                            divider: index < sys.btDevices.length - 1
                            onClicked: sys.pairBt(modelData.name)
                        }
                    }

                    ArchyRow {
                        visible: sys.btDevices.length === 0
                        glyph: "search"
                        title: "Nenhum dispositivo"
                        subtitle: "Ative o Bluetooth e procure"
                        divider: false
                        onClicked: sys.scanBt()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.container
                    opacity: sys.btOn ? 1 : 0.4

                    Text {
                        anchors.centerIn: parent
                        text: "Procurar dispositivos"
                        color: theme.blue
                        font.pixelSize: 13
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: sys.btOn
                        onClicked: sys.scanBt()
                        Accessible.name: "Procurar dispositivos"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ display
    Component {
        id: displayPage

        Flickable {
            anchors.fill: parent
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

                ArchyGroup {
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
                        ArchySlider {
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
                            font.pixelSize: 11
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
                        ArchySlider {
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
                            font.pixelSize: 11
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

                ArchyGroup {
                    header: "Saída de áudio"

                    Repeater {
                        model: sys.audioOutputs

                        delegate: ArchyRow {
                            glyph: "speaker"
                            title: modelData
                            rightText: sys.audioOutput === modelData ? "✓" : ""
                            divider: index < sys.audioOutputs.length - 1
                            onClicked: sys.setAudioOutput(modelData)
                        }
                    }
                }

                ArchyGroup {
                    header: "Energia"
                    footer: "O modo economia reduz animações e o intervalo de coleta do monitor."

                    ArchyRow {
                        glyph: "leaf"
                        title: "Modo economia"
                        subtitle: sys.ecoMode ? "Ativado" : "Desempenho equilibrado"
                        hasSwitch: true
                        checked: sys.ecoMode
                        divider: false
                        onToggled: sys.toggleFeature("ECO")
                    }
                }

                ArchyGroup {
                    header: "Firmware do display"
                    footer: "A versão é lida de sys.displayFirmware; a atualização usa sys.flashDisplayFirmware."

                    ArchyRow {
                        glyph: "monitor"
                        title: "Versão instalada"
                        rightText: settings.firmwareVersion()
                        divider: false
                    }

                    Rectangle {
                        width: parent.width
                        height: 44
                        radius: theme.radius
                        color: theme.fill
                        border.width: 1
                        border.color: theme.border

                        Text {
                            anchors.centerIn: parent
                            text: "Atualizar firmware"
                            color: theme.accent
                            font.pixelSize: 13
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: settings.confirmFirmware()
                            Accessible.name: "Atualizar firmware do display"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: true
                            Keys.onReturnPressed: settings.confirmFirmware()
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------- fonts
    Component {
        id: fontsPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: fontsColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: fontsColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "Família de fonte"
                    footer: "A seleção é aplicada a toda a interface com sys.setFont(name)."

                    Repeater {
                        model: (typeof sys.fonts !== "undefined" && sys.fonts)
                            ? sys.fonts : []

                        delegate: ArchyRow {
                            glyph: "edit"
                            title: settings.fontLabel(modelData)
                            rightText: settings.fontLabel(settings.currentFont)
                                === settings.fontLabel(modelData) ? "✓" : ""
                            divider: index < ((typeof sys.fonts !== "undefined" && sys.fonts)
                                ? sys.fonts.length - 1 : -1)
                            onClicked: {
                                if (typeof sys.setFont === "function")
                                    sys.setFont(settings.fontLabel(modelData))
                            }
                        }
                    }

                    ArchyRow {
                        visible: !((typeof sys.fonts !== "undefined" && sys.fonts)
                            && sys.fonts.length > 0)
                        glyph: "info"
                        title: "Nenhuma fonte disponível"
                        subtitle: "Instale fontes no sistema e reinicie o ArchyOS"
                        divider: false
                    }
                }
            }
        }
    }

    // --------------------------------------------------------- appearance
    Component {
        id: appearancePage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: appearanceColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: appearanceColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "Direção visual"
                    footer: "Cobre, Fósforo ou Cobalto: a mesma gramática, luz diferente."

                    ArchyPalette {
                        width: parent.width
                        height: 88
                    }
                }

                ArchyGroup {
                    header: "Tema"
                    footer: "Por padrão o automático escolhe Fósforo de dia e Cobre à noite."

                    ArchyRow {
                        glyph: "moon"
                        title: "Tema automático"
                        subtitle: settings.autoTheme()
                            ? "Dia: " + theme.names[1] + " · Noite: " + theme.names[0]
                            : "Direção fixa: " + theme.name
                        hasSwitch: true
                        checked: settings.autoTheme()
                        divider: false
                        onToggled: settings.setAutoTheme(!settings.autoTheme())
                    }
                }

                ArchyGroup {
                    header: "Papel de parede"
                    footer: "Escolha um degradê ou uma imagem salva no aparelho."
                    ArchyRow {
                        glyph: "image"
                        title: "Alterar papel de parede"
                        subtitle: theme.wallpaperKind === "image" ? "Imagem personalizada" : "Degradê Archy OS"
                        showChevron: true
                        divider: false
                        onClicked: settings.section = "wallpaper"
                    }
                }

                ArchyGroup {
                    header: "Movimento"
                    footer: "O modo economia reduz animações e o intervalo de coleta do monitor."
                    ArchyRow {
                        glyph: "leaf"
                        title: "Animações reduzidas"
                        subtitle: sys.ecoMode ? "Ativado" : "Desempenho equilibrado"
                        hasSwitch: true
                        checked: sys.ecoMode
                        divider: false
                        onToggled: sys.toggleFeature("ECO")
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------- wallpaper
    Component {
        id: wallpaperPage

        Flickable {
            anchors.fill: parent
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

                Row {
                    x: 2
                    spacing: 7

                    Rectangle {
                        width: 2
                        height: 10
                        color: theme.primary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "Direções visuais"
                        color: theme.outline
                        font.pixelSize: theme.microSize
                        font.bold: true
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: theme.capsSpacing
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Grid {
                    width: parent.width
                    columns: 2
                    spacing: 10

                    Repeater {
                        model: theme.wallpapers

                        delegate: Item {
                            width: (wallColumn.width - 10) / 2
                            height: 108

                            Rectangle {
                                anchors.fill: parent
                                radius: theme.radius
                                border.width: 1
                                border.color: theme.index === index ? theme.primary : theme.border
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: modelData.top }
                                    GradientStop { position: 0.55; color: modelData.mid }
                                    GradientStop { position: 1.0; color: modelData.bottom }
                                }

                                Rectangle {
                                    x: 0
                                    y: 10
                                    width: 2
                                    height: parent.height - 20
                                    color: modelData.accent
                                    opacity: theme.index === index ? 1 : 0.45
                                }

                                Rectangle {
                                    x: 10
                                    y: 9
                                    width: 6
                                    height: 6
                                    color: modelData.accent
                                    opacity: theme.index === index ? 1 : 0.4
                                }

                                Text {
                                    x: 10
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 9
                                    text: modelData.name
                                    color: theme.text
                                    font.pixelSize: theme.microSize
                                    font.bold: true
                                    font.capitalization: Font.AllUppercase
                                    font.letterSpacing: theme.capsSpacing
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    settings.pickPalette(index)
                                    theme.setWallpaper("gradient", String(index))
                                }
                                Accessible.name: "Tema " + modelData.name
                                Accessible.role: Accessible.Button
                            }
                        }
                    }
                }

                ArchyGroup {
                    header: "Imagens do aparelho"
                    footer: "Fotos salvas em Imagens ou na pasta de papéis de parede do Archy OS."

                    Repeater {
                        model: sys.wallpaperImages()

                        delegate: ArchyRow {
                            glyph: "image"
                            title: modelData.split("/").pop()
                            subtitle: "Usar como papel de parede"
                            divider: index < sys.wallpaperImages().length - 1
                            onClicked: theme.setWallpaper("image", modelData)
                        }
                    }

                    ArchyRow {
                        visible: sys.wallpaperImages().length === 0
                        glyph: "image"
                        title: "Nenhuma imagem encontrada"
                        subtitle: "Salve uma foto em Imagens e volte aqui"
                        divider: false
                    }
                }

                Text {
                    x: 4
                    width: parent.width - 8
                    text: theme.wallpaperKind === "image"
                          ? "Papel de parede atual: imagem personalizada. Toque em uma direção para voltar."
                          : "Três direções com a mesma gramática: chapa grafite, fita de luz e caret de acento. Sem quadriculado."
                    color: theme.outline
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                Rectangle {
                    width: Math.min(180, parent.width)
                    height: 40
                    radius: theme.radius
                    color: theme.fill
                    border.width: 1
                    border.color: theme.border

                    Text {
                        anchors.centerIn: parent
                        text: "Restaurar padrão"
                        color: theme.primary
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            theme.resetWallpaper()
                            settings.pickPalette(0)
                        }
                        Accessible.name: "Restaurar papel de parede padrão"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }

    // --------------------------------------------------------- background
    Component {
        id: backgroundPage

        Flickable {
            anchors.fill: parent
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

                ArchyGroup {
                    header: "Na memória"
                    footer: "Apps minimizados continuam vivos. Deslize o card para cima no App Switcher para encerrar."

                    Repeater {
                        model: sys.sessions

                        delegate: ArchyRow {
                            glyph: modelData.icon
                            title: modelData.name
                            subtitle: modelData.ram + " MB estimados"
                            rightText: "Fechar"
                            divider: index < sys.sessions.length - 1
                            onClicked: sys.closeApp(modelData.id)
                        }
                    }

                    ArchyRow {
                        visible: sys.sessions.length === 0
                        glyph: "apps"
                        title: "Nenhum app em segundo plano"
                        divider: false
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.container

                    Text {
                        anchors.centerIn: parent
                        text: "Fechar todos os apps"
                        color: theme.red
                        font.pixelSize: 13
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sys.closeAllApps()
                        Accessible.name: "Fechar todos os apps"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }

    // ----------------------------------------------------------- security
    Component {
        id: securityPage

        Flickable {
            anchors.fill: parent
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

                ArchyGroup {
                    header: "Bloqueio"

                    ArchyRow {
                        glyph: "lock"
                        title: "Exigir credencial"
                        subtitle: sys.lockEnabled ? "Ativo" : "Deslizar para desbloquear"
                        hasSwitch: true
                        checked: sys.lockEnabled
                        divider: false
                        onToggled: sys.setLockEnabled(!sys.lockEnabled)
                    }
                }

                ArchyGroup {
                    header: "PIN de 4 dígitos"
                    footer: "O PIN é guardado como hash SHA-256 no config.json."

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
                                    if (activeFocus)
                                        settings.inputFocus(pinField)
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
                        width: parent.width - 32
                        height: 44
                        radius: theme.radius
                        color: theme.blue

                        Text {
                            anchors.centerIn: parent
                            text: "Salvar PIN"
                            color: "#FFFFFF"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                settings.pinDraft = pinField.text
                                settings.savePin()
                            }
                            Accessible.name: "Salvar PIN"
                            Accessible.role: Accessible.Button
                        }
                    }

                    Item { width: 1; height: 8 }
                }

                ArchyGroup {
                    header: "Senha alfanumérica"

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
                                id: passwordField2
                                objectName: "settingsPassword"
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: TextInput.AlignVCenter
                                color: theme.text
                                font.pixelSize: 13
                                echoMode: TextInput.Password
                                selectionColor: theme.blue
                                property var commit: function () {
                                    if (typeof sys.setCredential === "function"
                                            && sys.setCredential("password", passwordField2.text)) {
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
                        width: parent.width - 32
                        height: 44
                        radius: theme.radius
                        color: theme.blue

                        Text {
                            anchors.centerIn: parent
                            text: "Salvar senha"
                            color: "#FFFFFF"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: passwordField2.commit()
                            Accessible.name: "Salvar senha"
                            Accessible.role: Accessible.Button
                        }
                    }

                    Item { width: 1; height: 8 }
                }

                ArchyGroup {
                    header: "Segunda etapa"
                    footer: "Códigos de uso único e TOTP protegem o acesso ao cofre e à VPS."

                    ArchyRow {
                        glyph: "key"
                        title: "Autenticação em duas etapas"
                        subtitle: settings.totpCount() + " contas configuradas"
                        showChevron: true
                        divider: true
                        onClicked: {
                            if (typeof sys.totpAccounts === "function") {
                                var accounts = sys.totpAccounts() || []
                                totpSheet.accounts = accounts
                            }
                            totpSheet.open = true
                        }
                    }
                    ArchyRow {
                        glyph: "restore"
                        title: "Códigos de recuperação"
                        showChevron: true
                        divider: false
                        onClicked: recoverySheet.open = true
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------- safety
    Component {
        id: safetyPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: safetyColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: safetyColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: safetyCard.height + 24
                    radius: theme.radius
                    color: settings.safeMode()
                        ? Qt.rgba(1, 0.62, 0.25, 0.10)
                        : theme.container
                    border.width: 1
                    border.color: settings.safeMode()
                        ? Qt.rgba(1, 0.62, 0.25, 0.32)
                        : theme.press

                    Column {
                        id: safetyCard
                        x: 12
                        y: 12
                        width: parent.width - 24
                        spacing: 8

                        Row {
                            width: parent.width
                            spacing: 8

                            Rectangle {
                                width: 40
                                height: 40
                                radius: theme.radius
                                color: settings.safeMode() ? theme.orange : theme.green
                                Icon {
                                    anchors.centerIn: parent
                                    name: "shield"
                                    size: 20
                                    color: "#FFFFFF"
                                }
                            }
                            Column {
                                width: parent.width - 48
                                spacing: 2

                                Text {
                                    text: "Modo Seguro"
                                    color: theme.text
                                    font.pixelSize: 15
                                    font.bold: true
                                }
                                Text {
                                    text: settings.safeMode() ? "Ativo nesta sessão" : "Disponível para recuperação"
                                    color: settings.safeMode() ? theme.orange : theme.subtext
                                    font.pixelSize: 11
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: "No Modo Seguro o ArchyOS inicia com serviços e apps de terceiros desativados. "
                                + "Use-o para remover uma atualizaçãoproblemática ou corrigir um app que impede o boot."
                            color: theme.subtext
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            lineHeight: 1.2
                        }

                        Text {
                            visible: settings.feature("enableSafeMode", true)
                            width: parent.width
                            text: "Recurso habilitado nas configurações avançadas."
                            color: theme.outline
                            font.pixelSize: 11
                        }

                        Rectangle {
                            visible: settings.safeMode()
                            width: parent.width
                            height: 44
                            radius: theme.radius
                            color: theme.accent

                            Text {
                                anchors.centerIn: parent
                                text: "Sair do Safe Mode"
                                color: "#FFFFFF"
                                font.pixelSize: 13
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: settings.rebootSafe()
                                Accessible.name: "Sair do Modo Seguro"
                                Accessible.role: Accessible.Button
                                Keys.onReturnPressed: settings.rebootSafe()
                            }
                        }
                    }
                }

                ArchyGroup {
                    header: "Estado"

                    ArchyRow {
                        glyph: "shield"
                        title: "Sessão atual"
                        rightText: settings.safeMode() ? "Segura" : "Normal"
                        divider: false
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ advanced
    Component {
        id: advancedPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: advancedColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: advancedColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                Rectangle {
                    visible: settings.feature("enableStoreUpdates", true)
                             || settings.feature("enableUiUpdates", true)
                    width: parent.width
                    height: unifiedColumn.height + 24
                    radius: theme.radius
                    color: theme.container
                    border.width: 1
                    border.color: theme.border

                    Column {
                        id: unifiedColumn
                        x: 12
                        y: 12
                        width: parent.width - 24
                        spacing: 7

                        Row {
                            width: parent.width
                            spacing: 8

                            Text {
                                text: "ArchyOS Update"
                                color: theme.text
                                font.pixelSize: 13
                                font.bold: true
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Rectangle {
                                radius: theme.radius
                                height: 22
                                width: stateLabel.implicitWidth + 16
                                color: settings.updateFailed()
                                    ? Qt.rgba(1, 0.27, 0.23, 0.18)
                                    : Qt.rgba(0.27, 0.85, 0.53, 0.16)
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    id: stateLabel
                                    anchors.centerIn: parent
                                    text: settings.updateBadgeText()
                                    color: settings.updateFailed() ? theme.red : theme.green
                                    font.pixelSize: 11
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                            }
                            LoadingSpinner {
                                visible: settings.updateState() === "applying"
                                         || settings.uiUpdateState() === "applying"
                                running: visible
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Text {
                            width: parent.width
                            text: settings.updateStatusText()
                            color: settings.updateFailed() ? theme.red
                                 : settings.hasReadyUpdate() ? theme.primary
                                 : settings.hasAvailableUpdate() ? theme.accent : theme.green
                            font.pixelSize: 12
                            font.bold: settings.hasReadyUpdate() || settings.hasAvailableUpdate()
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            visible: settings.updateSizeText() !== ""
                            width: parent.width
                            text: settings.updateSizeText()
                            color: theme.subtext
                            font.pixelSize: 11
                        }
                        Text {
                            visible: settings.uiInfoValue("version", "") !== ""
                            width: parent.width
                            text: "UI " + settings.uiInfoValue("version", "")
                            color: theme.subtext
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: settings.infoValue("version", "") !== ""
                            width: parent.width
                            text: "Sistema " + settings.infoValue("version", "")
                            color: theme.subtext
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: settings.updateChangelogText() !== ""
                            width: parent.width
                            text: "Novidades: " + settings.updateChangelogText()
                            color: theme.subtext
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            width: parent.width
                            height: 5
                            radius: theme.radius
                            color: theme.high

                            Rectangle {
                                width: parent.width * settings.updateProgress()
                                height: parent.height
                                radius: theme.radius
                                color: settings.updateFailed() ? theme.red : theme.accent
                                Behavior on width {
                                    NumberAnimation { duration: settings.animMs }
                                }
                            }
                        }

                        Row {
                            visible: !settings.hasReadyUpdate()
                            width: parent.width
                            height: 44
                            spacing: 8

                            Rectangle {
                                width: parent.width
                                height: parent.height
                                radius: theme.radius
                                color: theme.blue

                                Text {
                                    anchors.centerIn: parent
                                    text: settings.unifiedButtonLabel()
                                    color: "#FFFFFF"
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: settings.confirmUpdateAll()
                                    Accessible.name: settings.unifiedButtonLabel() + " ArchyOS Update"
                                    Accessible.role: Accessible.Button
                                    Keys.onReturnPressed: settings.confirmUpdateAll()
                                }
                            }
                        }

                        Row {
                            visible: settings.hasReadyUpdate()
                            width: parent.width
                            height: 44
                            spacing: 8

                            Rectangle {
                                width: (parent.width - 8) / 2
                                height: parent.height
                                radius: theme.radius
                                color: theme.primary

                                Text {
                                    anchors.centerIn: parent
                                    text: "Aplicar"
                                    color: theme.onPrimary
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: settings.confirmApplyUpdate()
                                    Accessible.name: "Aplicar ArchyOS Update"
                                    Accessible.role: Accessible.Button
                                    Keys.onReturnPressed: settings.confirmApplyUpdate()
                                }
                            }

                            Rectangle {
                                width: (parent.width - 8) / 2
                                height: parent.height
                                radius: theme.radius
                                color: theme.fill
                                border.width: 1
                                border.color: theme.border

                                Text {
                                    anchors.centerIn: parent
                                    text: "Descartar"
                                    color: theme.text
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: settings.confirmDiscardUpdate()
                                    Accessible.name: "Descartar atualização baixada"
                                    Accessible.role: Accessible.Button
                                    Keys.onReturnPressed: settings.confirmDiscardUpdate()
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: "Verificação automática em segundo plano. Nada é aplicado sem confirmação."
                            color: theme.outline
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                ArchyGroup {
                    header: "Recursos"
                    footer: "As flags são lidas de sys.featureEnabled; quando disponível, sys.setFeatureFlag persiste a mudança."

                    ArchyRow {
                        glyph: "cloud"
                        title: "enableCloud"
                        subtitle: "Backup e sincronização na VPS"
                        hasSwitch: true
                        checked: settings.feature("enableCloud", true)
                        onToggled: settings.setFeature("enableCloud", !settings.feature("enableCloud", true))
                    }
                    ArchyRow {
                        glyph: "refresh"
                        title: "enableStoreUpdates"
                        subtitle: "ArchyOS System: imagem completa pela Store"
                        hasSwitch: true
                        checked: settings.feature("enableStoreUpdates", true)
                        onToggled: settings.setFeature("enableStoreUpdates", !settings.feature("enableStoreUpdates", true))
                    }
                    ArchyRow {
                        glyph: "settings"
                        title: "enableUiUpdates"
                        subtitle: "ArchyOS UI: QML e configuração em poucos MB"
                        hasSwitch: true
                        checked: settings.feature("enableUiUpdates", true)
                        onToggled: settings.setFeature("enableUiUpdates", !settings.feature("enableUiUpdates", true))
                    }
                    ArchyRow {
                        glyph: "widgets"
                        title: "enableWidgets"
                        subtitle: "Widgets na tela inicial"
                        hasSwitch: true
                        checked: settings.feature("enableWidgets", true)
                        onToggled: settings.setFeature("enableWidgets", !settings.feature("enableWidgets", true))
                    }
                    ArchyRow {
                        glyph: "shield"
                        title: "enableSafeMode"
                        subtitle: "Modo de recuperação"
                        hasSwitch: true
                        checked: settings.feature("enableSafeMode", true)
                        onToggled: settings.setFeature("enableSafeMode", !settings.feature("enableSafeMode", true))
                    }
                    ArchyRow {
                        glyph: "check"
                        title: "enableOnboarding"
                        subtitle: "Assistente de primeira inicialização"
                        hasSwitch: true
                        checked: settings.feature("enableOnboarding", true)
                        onToggled: settings.setFeature("enableOnboarding", !settings.feature("enableOnboarding", true))
                    }
                    ArchyRow {
                        glyph: "leaf"
                        title: "enableEcoMode"
                        subtitle: "Animações reduzidas e coleta mais lenta"
                        hasSwitch: true
                        checked: settings.feature("enableEcoMode", sys.ecoMode)
                        divider: false
                        onToggled: settings.setFeature("enableEcoMode", !settings.feature("enableEcoMode", sys.ecoMode))
                    }
                    ArchyRow {
                        glyph: "apps"
                        title: "enableExternalApps"
                        subtitle: "Entradas .desktop do sistema"
                        hasSwitch: true
                        checked: settings.feature("enableExternalApps", true)
                        onToggled: settings.setFeature("enableExternalApps", !settings.feature("enableExternalApps", true))
                    }
                    ArchyRow {
                        glyph: "info"
                        title: "enableTelemetry"
                        subtitle: "Envio anônimo de diagnósticos"
                        hasSwitch: true
                        checked: settings.feature("enableTelemetry", false)
                        divider: false
                        onToggled: settings.setFeature("enableTelemetry", !settings.feature("enableTelemetry", false))
                    }
                }
            }
        }
    }

    // ----------------------------------------------------------- apps page
    Component {
        id: appsPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: appsColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: appsColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "Instalados no sistema"

                    ArchyRow {
                        glyph: "refresh"
                        title: "Procurar de novo"
                        subtitle: "Relê /usr/share/applications e os temas de ícones"
                        showChevron: true
                        divider: sys.externalApps.length > 0
                        onClicked: sys.refreshExternalApps()
                    }

                    Repeater {
                        model: sys.externalApps

                        delegate: ArchyRow {
                            appId: modelData.id
                            title: modelData.name
                            divider: index < sys.externalApps.length - 1
                            onClicked: sys.launchExternal(modelData.id)
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: sys.externalApps.length === 0
                    text: "Nenhum app .desktop encontrado. Instale pelo pacman e procure de novo."
                    color: theme.outline
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    // --------------------------------------------------------------- about
    Component {
        id: aboutPage

        Flickable {
            anchors.fill: parent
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

                ArchyGroup {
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

                        delegate: ArchyRow {
                            title: modelData.label
                            subtitle: modelData.value
                            divider: index < 6
                        }
                    }
                }

                ArchyGroup {
                    header: "Rede"

                    Repeater {
                        model: [
                            { label: "Endereço IP", value: sys.ip },
                            { label: "MAC", value: sys.mac },
                            { label: "Wi-Fi", value: sys.ssid }
                        ]

                        delegate: ArchyRow {
                            title: modelData.label
                            subtitle: modelData.value
                            divider: index < 2
                        }
                    }
                }

                ArchyGroup {
                    header: "Armazenamento"

                    Repeater {
                        model: sys.storages

                        delegate: ArchyRow {
                            glyph: modelData.name.indexOf("USB") >= 0 ? "usb" : "files"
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
                    font.pixelSize: 11
                }
            }
        }
    }

    // --------------------------------------------------------------- cloud
    Component {
        id: cloudPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: cloudColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: cloudColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: 80
                    radius: theme.radius
                    color: theme.container

                    Row {
                        x: 12
                        y: 18
                        spacing: 12

                        Rectangle {
                            width: 44
                            height: 44
                            radius: theme.radius
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: theme.blue }
                                GradientStop { position: 1.0; color: theme.indigo }
                            }
                            Icon { anchors.centerIn: parent; name: "shield"; size: 21; color: "#FFFFFF" }
                        }
                        Column {
                            y: 2
                            spacing: 2

                            Text {
                                text: "Archy Cloud"
                                color: theme.text
                                font.pixelSize: 15
                                font.bold: true
                            }
                            Text {
                                text: "Backup criptografado em lazaro@163.176.170.31"
                                color: theme.outline
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                width: Math.min(200, cloudColumn.width - 90)
                            }
                            Text {
                                text: "~/ArchyCloudBackup · SSH + AES-256"
                                color: theme.accent
                                font.pixelSize: 11
                            }
                        }
                    }
                }

                ArchyGroup {
                    header: "Sincronização"
                    footer: "Notas, cofre e 2FA, desenhos, configurações, temas e lista de apps instalados."

                    ArchyRow {
                        glyph: "clock"
                        title: "Último backup"
                        rightText: sys.cloudLastBackup
                    }
                    ArchyRow {
                        glyph: "server"
                        title: "Espaço na VPS"
                        rightText: sys.cloudBytesText
                    }
                    ArchyRow {
                        title: "Backup automático via Wi-Fi"
                        subtitle: "Diário quando houver rede ativa"
                        hasSwitch: true
                        checked: sys.cloudAuto
                        divider: false
                        onToggled: sys.cloudSetAuto(!sys.cloudAuto)
                    }
                }

                Rectangle {
                    visible: typeof sys.cloudError === "string" && sys.cloudError !== ""
                    width: parent.width
                    height: cloudErrorColumn.height + 16
                    radius: theme.radius
                    color: Qt.rgba(1, 0.27, 0.23, 0.10)
                    border.width: 1
                    border.color: Qt.rgba(1, 0.27, 0.23, 0.28)

                    Column {
                        id: cloudErrorColumn
                        x: 10
                        y: 8
                        width: parent.width - 20
                        spacing: 6

                        Text {
                            width: parent.width
                            text: "Erro do Cloud: " + sys.cloudError
                            color: theme.red
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            width: 112
                            height: 44
                            radius: theme.radius
                            color: theme.fill

                            Text {
                                anchors.centerIn: parent
                                text: "Fixar chave e tentar"
                                color: theme.blue
                                font.pixelSize: 12
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !sys.cloudBusy
                                onClicked: {
                                    if (typeof sys.pinCloudHostKey === "function")
                                        sys.pinCloudHostKey()
                                    sys.cloudRefresh()
                                }
                                Accessible.name: "Fixar chave do host e tentar novamente"
                                Accessible.role: Accessible.Button
                            }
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
                            anchors.verticalCenter: parent.verticalCenter
                            text: sys.cloudBusy ? "Sincronizando com a VPS…" : "Fazer Backup Agora"
                            color: sys.cloudBusy ? theme.outline : "#FFFFFF"
                            font.pixelSize: 12
                            font.bold: true
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !sys.cloudBusy
                        onClicked: sys.cloudBackup()
                        Accessible.name: "Fazer backup agora"
                        Accessible.role: Accessible.Button
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: "Restaurar Backup da VPS"
                        color: theme.text
                        font.pixelSize: 12
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !sys.cloudBusy
                        onClicked: sys.cloudRestore()
                        Accessible.name: "Restaurar backup da VPS"
                        Accessible.role: Accessible.Button
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.blue

                    Text {
                        anchors.centerIn: parent
                        text: "Restaurar itens selecionados"
                        color: "#FFFFFF"
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: restoreSheet.open = true
                        Accessible.name: "Restaurar itens selecionados"
                        Accessible.role: Accessible.Button
                    }
                }

                ArchyGroup {
                    header: "Retenção de backups"
                    footer: "Quantidade de cópias diárias, semanais e mensais mantidas na VPS."

                    Repeater {
                        model: [
                            { key: "daily", label: "Diários" },
                            { key: "weekly", label: "Semanais" },
                            { key: "monthly", label: "Mensais" }
                        ]

                        delegate: Item {
                            width: parent.width
                            height: 48

                            property int amount: {
                                var data = ({ daily: 7, weekly: 4, monthly: 3 })
                                try { data = JSON.parse(settings.retentionJson()) } catch (e) {}
                                return Number(data[modelData.key] || 0)
                            }

                            Text {
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: theme.text
                                font.pixelSize: 12
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4

                                Rectangle {
                                    width: 44
                                    height: 44
                                    radius: theme.radius
                                    color: theme.fill

                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: theme.text
                                        font.pixelSize: 16
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: settings.setRetention(modelData.key, Math.max(0, amount - 1))
                                        Accessible.name: "Reduzir " + modelData.label
                                        Accessible.role: Accessible.Button
                                    }
                                }

                                Text {
                                    width: 28
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: amount + ""
                                    color: theme.accent
                                    font.pixelSize: 13
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                }

                                Rectangle {
                                    width: 44
                                    height: 44
                                    radius: theme.radius
                                    color: theme.fill

                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: theme.text
                                        font.pixelSize: 16
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: settings.setRetention(modelData.key, Math.min(30, amount + 1))
                                        Accessible.name: "Aumentar " + modelData.label
                                        Accessible.role: Accessible.Button
                                    }
                                }
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: "Trocar o cartão SD: restaure com a mesma chave SSH usada no backup."
                    color: theme.outline
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    // --------------------------------------------------------------- touch
    Component {
        id: touchPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: touchColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: touchColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "Calibração"
                    footer: "Toque nos quatro alvos na ordem: superior esquerdo, superior direito, inferior esquerdo e inferior direito."

                    Item {
                        width: parent.width
                        height: 168

                        Grid {
                            x: 24
                            y: 12
                            columns: 2
                            spacing: 18

                            Repeater {
                                model: [
                                    { x: 12, y: 12, label: "1" },
                                    { x: 288, y: 12, label: "2" },
                                    { x: 12, y: 428, label: "3" },
                                    { x: 288, y: 428, label: "4" }
                                ]

                                delegate: Rectangle {
                                    width: 100
                                    height: 60
                                    radius: theme.radius
                                    property bool done: index < settings.calibrationPoints().length

                                    color: done ? theme.blue : theme.high
                                    border.width: 1
                                    border.color: done ? theme.blue : theme.press

                                    Text {
                                        anchors.centerIn: parent
                                        text: done ? "✓" : modelData.label
                                        color: "#FFFFFF"
                                        font.pixelSize: done ? 18 : 13
                                        font.bold: true
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: settings.addCalibrationPoint(modelData.x, modelData.y)
                                        Accessible.name: "Alvo " + modelData.label
                                        Accessible.role: Accessible.Button
                                        activeFocusOnTab: true
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: 52

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            Rectangle {
                                width: 120
                                height: 44
                                radius: theme.radius
                                color: theme.fill

                                Text {
                                    anchors.centerIn: parent
                                    text: "Redefinir"
                                    color: theme.text
                                    font.pixelSize: 12
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: settings.resetCalibration()
                                    Accessible.name: "Redefinir calibração"
                                    Accessible.role: Accessible.Button
                                }
                            }

                            Rectangle {
                                width: 120
                                height: 44
                                radius: theme.radius
                                color: settings.calibrationPoints().length >= 4 ? theme.blue : theme.fill

                                Text {
                                    anchors.centerIn: parent
                                    text: "Aplicar"
                                    color: settings.calibrationPoints().length >= 4 ? "#FFFFFF" : theme.outline
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: settings.calibrationPoints().length >= 4
                                    onClicked: settings.applyCalibration()
                                    Accessible.name: "Aplicar calibração"
                                    Accessible.role: Accessible.Button
                                }
                            }
                        }
                    }
                }

                ArchyGroup {
                    header: "Auto-teste de hardware"
                    footer: "Cada teste é executado isoladamente e o resultado fica no relatório."

                    Repeater {
                        model: settings.hardwareTests()

                        delegate: Item {
                            width: parent.width
                            height: 48

                            Text {
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(modelData).charAt(0).toUpperCase() + String(modelData).slice(1)
                                color: theme.text
                                font.pixelSize: 12
                            }

                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 96
                                anchors.verticalCenter: parent.verticalCenter
                                width: 90
                                text: {
                                    for (var i = 0; i < settings.hardwareResults.length; i++)
                                        if (settings.hardwareResults[i].name === modelData)
                                            return settings.hardwareResults[i].result
                                    return "—"
                                }
                                color: theme.outline
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                width: 80
                                height: 44
                                radius: theme.radius
                                color: theme.blue

                                Text {
                                    anchors.centerIn: parent
                                    text: "Testar"
                                    color: "#FFFFFF"
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: settings.runHardwareTest(String(modelData))
                                    Accessible.name: "Testar " + modelData
                                    Accessible.role: Accessible.Button
                                }
                            }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: theme.separator
                                opacity: 0.4
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: "Ver relatório completo"
                        color: theme.blue
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            var report = settings.hardwareReport()
                            if (typeof sys.showToast === "function")
                                sys.showToast(JSON.stringify(report).slice(0, 90))
                        }
                        Accessible.name: "Ver relatório de hardware"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }

    // ----------------------------------------------------------- developer
    Component {
        id: developerPage

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: devColumn.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: devColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                ArchyGroup {
                    header: "Diagnóstico"

                    ArchyRow {
                        glyph: "terminal"
                        title: "Registros do sistema"
                        subtitle: "Filtrar, ler e exportar logs"
                        showChevron: true
                        divider: true
                        onClicked: logsSheet.open = true
                    }
                    ArchyRow {
                        glyph: "image"
                        title: "Capturar tela"
                        subtitle: "Salvar screenshot no armazenamento"
                        showChevron: true
                        divider: true
                        onClicked: {
                            if (typeof sys.takeScreenshot === "function")
                                sys.takeScreenshot("ajustes")
                        }
                    }
                    ArchyRow {
                        glyph: "info"
                        title: "Notas de lançamento"
                        subtitle: {
                            if (typeof sys.releaseNotes === "function")
                                return String(sys.releaseNotes() || "").slice(0, 34)
                            return "Ver mudanças desta versão"
                        }
                        showChevron: true
                        divider: false
                        onClicked: {
                            var notes = (typeof sys.releaseNotes === "function") ? sys.releaseNotes() : []
                            var text = ""
                            if (typeof notes === "object" && notes && notes.length)
                                text = notes.join("\n")
                            else
                                text = String(notes || "Sem notas disponíveis")
                            if (typeof sys.showToast === "function")
                                sys.showToast(text.slice(0, 100))
                        }
                    }
                }

                ArchyGroup {
                    header: "Tela inicial"
                    footer: "Toque direto nos ícones e controles; sem atalhos por gesto."

                    ArchyRow {
                        glyph: "grid"
                        title: "Widgets na tela inicial"
                        hasSwitch: true
                        checked: typeof sys.widgetsEnabled !== "undefined" ? sys.widgetsEnabled : true
                        divider: false
                        onToggled: settings.setFeature("enableWidgets", !settings.feature("enableWidgets", true))
                    }
                }

                Item {
                    width: parent.width
                    height: settings.gpioButtonAvailable() ? gpioGroup.height : 0
                    clip: true

                    ArchyGroup {
                        id: gpioGroup
                        header: "Botão externo (GPIO)"
                        footer: "Botão físico opcional ligado ao GPIO, nunca um botão na caneta."

                        ArchyRow {
                            glyph: "power"
                            title: "Botão externo conectado"
                            subtitle: "Disponível apenas neste dispositivo"
                            divider: false
                        }
                    }
                }

                ArchyGroup {
                    header: "Tela cheia por app"

                    Repeater {
                        model: (typeof sys.fullscreenApps !== "undefined" && sys.fullscreenApps) ? sys.fullscreenApps : []

                        delegate: ArchyRow {
                            title: String(modelData)
                            subtitle: "Ocultar barras do sistema"
                            showChevron: true
                            divider: index < ((typeof sys.fullscreenApps !== "undefined" && sys.fullscreenApps) ? sys.fullscreenApps.length : 0) - 1
                            onClicked: {
                                if (typeof sys.requestFullscreen === "function")
                                    sys.requestFullscreen(String(modelData))
                            }
                        }
                    }
                }
            }
        }
    }

    RecoveryCodesSheet {
        id: recoverySheet
        anchors.fill: parent
        z: 12
        onInputFocus: (field) => settings.inputFocus(field)
        onDismissKeyboard: settings.dismissKeyboard()
    }

    TotpSheet {
        id: totpSheet
        anchors.fill: parent
        z: 12
        onInputFocus: (field) => settings.inputFocus(field)
        onDismissKeyboard: settings.dismissKeyboard()
    }

    RestorePreviewSheet {
        id: restoreSheet
        anchors.fill: parent
        z: 12
    }

    LogsViewer {
        id: logsSheet
        anchors.fill: parent
        z: 12
        onInputFocus: (field) => settings.inputFocus(field)
        onDismissKeyboard: settings.dismissKeyboard()
    }

    PowerDialog {
        id: updateConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "APPLY")
                settings.applyUpdate()
            updateConfirm.open = false
        }
        onDismissed: updateConfirm.open = false
    }

    PowerDialog {
        id: uiApplyConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "APPLY")
                settings.applyUiUpdate()
            uiApplyConfirm.open = false
        }
        onDismissed: uiApplyConfirm.open = false
    }

    PowerDialog {
        id: updateAllConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "UPDATE")
                settings.unifiedUpdateAction()
            updateAllConfirm.open = false
        }
        onDismissed: updateAllConfirm.open = false
    }

    PowerDialog {
        id: applyAllConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "APPLY")
                settings.unifiedApply()
            applyAllConfirm.open = false
        }
        onDismissed: applyAllConfirm.open = false
    }

    PowerDialog {
        id: rollbackAllConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "DISCARD")
                settings.discardPendingUpdates()
            rollbackAllConfirm.open = false
        }
        onDismissed: rollbackAllConfirm.open = false
    }

    PowerDialog {
        id: firmwareConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "FLASH")
                settings.flashFirmware()
            firmwareConfirm.open = false
        }
        onDismissed: firmwareConfirm.open = false
    }
}
