import QtQuick
import QtQuick.Window
import "ui"

// Archy OS shell: 320x480 portrait, direct touch and explicit controls.
Window {
    id: root
    width: 320
    height: 480
    minimumWidth: 320
    maximumWidth: 320
    minimumHeight: 480
    maximumHeight: 480
    visible: true
    title: "ArchyOS"
    color: "#000000"
    flags: Qt.Window | Qt.FramelessWindowHint

    readonly property int sbH: 30
    readonly property int hiH: 40
    readonly property int animMs: sys.ecoMode ? 110 : 240

    property bool locked: true
    property string activeApp: ""
    property var openedApps: []
    property bool ccOpen: false
    property bool ncOpen: false
    property string updateActionNotifId: ""
    property string updateActionKind: ""
    property bool switcherOpen: false
    property bool powerOpen: false
    property bool keyboardOpen: false
    property var textTarget: null
    property string toastText: ""
    property bool toastVisible: false
    property bool onboardingVisible: false
    property bool onboardingBypass: false
    property bool spotlightOpen: false
    readonly property bool safeModeActive: typeof sys.safeMode === "boolean" && sys.safeMode
    readonly property bool overlayOpen: ccOpen || ncOpen || switcherOpen || powerOpen || spotlightOpen
    property int contentTop: root.sbH + (root.safeModeActive && !root.locked && !root.onboardingVisible ? 34 : 0)

    function appItem(id) {
        for (var i = 0; i < appRepeater.count; i++) {
            var slot = appRepeater.itemAt(i)
            if (slot && slot.appId === id)
                return slot.loadedApp
        }
        return null
    }

    function appMeta(id) {
        var list = sys.appsCatalog
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id)
                return list[i]
        return { "id": id, "name": id, "icon": "grid", "tint": "#C98241" }
    }

    function closeCurtains() {
        ccOpen = false
        ncOpen = false
    }

    function openCurtain(kind) {
        hideKeyboard()
        switcherOpen = false
        if (kind === "cc") {
            ccOpen = true
            ncOpen = false
        } else {
            ncOpen = true
            ccOpen = false
        }
    }

    function launchApp(id) {
        // Apps from the Arch repositories are OS processes with their own window,
        // not a QML screen, so they never enter the shell's session list.
        if (String(id).indexOf("ext:") === 0) {
            hideKeyboard()
            sys.launchExternal(id)
            return
        }
        hideKeyboard()
        closeCurtains()
        switcherOpen = false
        powerOpen = false
        if (openedApps.indexOf(id) < 0) {
            var list = openedApps.slice()
            list.push(id)
            openedApps = list
        }
        activeApp = id
        sys.openApp(id)
    }

    property string pendingSettingsSection: ""

    function applyPendingSettings() {
        if (pendingSettingsSection === "")
            return
        var item = appItem("settings")
        if (item && typeof item.openSection === "function") {
            item.openSection(pendingSettingsSection)
            pendingSettingsSection = ""
        }
    }

    function openSettingsSection(section) {
        pendingSettingsSection = section
        if (root.activeApp !== "settings")
            launchApp("settings")
        applyPendingSettings()
    }

    function goHome() {
        hideKeyboard()
        activeApp = ""
        closeCurtains()
        switcherOpen = false
        powerOpen = false
    }

    function openSwitcher() {
        hideKeyboard()
        closeCurtains()
        switcherOpen = true
    }

    function bottomAction(action) {
        if (action === "home")
            goHome()
        else if (action === "search")
            openSpotlight()
        else if (action === "tasks")
            openSwitcher()
        else if (action === "alerts")
            openCurtain("nc")
    }

    function closeApp(id) {
        sys.closeApp(id)
        var list = openedApps.slice()
        var index = list.indexOf(id)
        if (index >= 0) {
            list.splice(index, 1)
            openedApps = list
        }
        if (activeApp === id)
            activeApp = ""
    }

    function lockNow() {
        hideKeyboard()
        activeApp = ""
        closeCurtains()
        switcherOpen = false
        powerOpen = false
        locked = true
    }

    function bindInput(field) {
        textTarget = field
        keyboardOpen = true
        Qt.inputMethod.hide()
    }

    function hideKeyboard() {
        Qt.inputMethod.hide()
        if (textTarget)
            textTarget.focus = false
        textTarget = null
        keyboardOpen = false
    }

    function insertText(value) {
        if (!textTarget)
            return
        var ti = textTarget
        if (ti.selectionStart !== undefined && ti.selectionStart !== ti.selectionEnd)
            ti.remove(ti.selectionStart, ti.selectionEnd)
        var pos = ti.cursorPosition
        ti.insert(pos, value)
        ti.cursorPosition = pos + value.length
    }

    function backspaceText() {
        if (!textTarget)
            return
        var ti = textTarget
        if (ti.selectionStart !== undefined && ti.selectionEnd !== undefined
                && ti.selectionStart !== ti.selectionEnd)
            ti.remove(ti.selectionStart, ti.selectionEnd)
        else if (ti.cursorPosition > 0)
            ti.remove(ti.cursorPosition - 1, ti.cursorPosition)
    }

    function enterPressed() {
        if (textTarget && typeof textTarget.commit === "function")
            textTarget.commit()
    }

    function showToast(message) {
        toastText = message
        toastVisible = true
        toastTimer.restart()
    }

    // -- onboarding -------------------------------------------------------
    function cliHas(flag) {
        var args = []
        try {
            if (Qt.application && Qt.application.arguments)
                args = Qt.application.arguments
        } catch (e) {
            args = []
        }
        for (var i = 0; i < args.length; i++) {
            var value = String(args[i])
            if (value === flag || value.indexOf(flag + "=") === 0)
                return true
        }
        return false
    }

    function shouldShowOnboarding() {
        if (root.onboardingBypass || root.safeModeActive)
            return false
        if (typeof sys.onboardingComplete !== "boolean")
            return false
        if (typeof sys.activeApp === "string" && sys.activeApp !== "")
            return false
        if (typeof sys.featureEnabled === "function"
                && !sys.featureEnabled("enableOnboarding"))
            return false
        return !sys.onboardingComplete
    }

    function startOnboarding() {
        hideKeyboard()
        activeApp = ""
        closeCurtains()
        switcherOpen = false
        powerOpen = false
        onboardingVisible = true
    }

    function finishOnboarding() {
        onboardingVisible = false
        showToast("Configuração inicial concluída")
    }

    function skipOnboarding() {
        var item = onboardingLoader.item
        if (item && typeof item.skip === "function")
            item.skip()
        else
            onboardingVisible = false
    }

    function openSpotlight() {
        hideKeyboard()
        closeCurtains()
        switcherOpen = false
        spotlightOpen = true
    }

    function closeSpotlight() {
        spotlightOpen = false
        hideKeyboard()
    }

    // Hardware back / escape: unwind one layer at a time.
    function goBack() {
        if (spotlightOpen) {
            closeSpotlight()
            return
        }
        if (onboardingVisible) {
            skipOnboarding()
            return
        }
        if (powerOpen) {
            powerOpen = false
            return
        }
        if (switcherOpen) {
            switcherOpen = false
            return
        }
        if (ccOpen || ncOpen) {
            closeCurtains()
            return
        }
        if (keyboardOpen) {
            hideKeyboard()
            return
        }
        if (activeApp !== "") {
            var item = appItem(activeApp)
            if (item && typeof item.goBack === "function")
                item.goBack()
            else
                goHome()
            return
        }
    }

    function syncOpenedApps() {
        var ids = []
        for (var i = 0; i < sys.sessions.length; i++)
            ids.push(sys.sessions[i].id)
        var next = []
        for (var j = 0; j < openedApps.length; j++) {
            if (ids.indexOf(openedApps[j]) >= 0)
                next.push(openedApps[j])
        }
        if (next.length !== openedApps.length) {
            openedApps = next
            if (activeApp !== "" && next.indexOf(activeApp) < 0)
                goHome()
        }
    }

    Connections {
        target: sys
        function onToastRequested(message) { root.showToast(message) }
        function onLockRequested() { root.lockNow() }
        function onSessionsChanged() { root.syncOpenedApps() }
        // Auto theme and manual palette picks both arrive here, so the whole
        // shell (panels, wallpaper, icon artwork) re-tints in the same frame.
        function onThemePaletteRequested(index) { theme.setPalette(index) }
    }

    Component.onCompleted: {
        root.onboardingBypass = cliHas("--selftest") || cliHas("--shot")
            || cliHas("--open") || cliHas("--skip-onboarding")
            || (typeof sys.skipOnboarding !== "undefined" && sys.skipOnboarding === true)
            || (typeof sys.selftest !== "undefined" && sys.selftest === true)
        onboardingTimer.start()
    }

    Timer {
        id: onboardingTimer
        interval: 420
        onTriggered: {
            if (root.shouldShowOnboarding())
                root.startOnboarding()
        }
    }

    Wallpaper {
        anchors.fill: parent
        z: 0
    }

    // ------------------------------------------------------------ home
    HomeScreen {
        id: home
        x: 0
        y: root.contentTop
        width: root.width
        height: root.height - root.contentTop - root.hiH
        z: 1
        readonly property bool shown: !root.locked && root.activeApp === "" && !root.overlayOpen
        visible: home.opacity > 0.01
        opacity: home.shown ? 1 : 0
        scale: 0.985 + 0.015 * home.opacity
        transformOrigin: Item.Center
        // Launcher settles upward instead of popping: 10 px of travel.
        transform: Translate {
            y: home.shown ? 0 : 10
            Behavior on y {
                NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic }
            }
        }
        Behavior on opacity {
            NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic }
        }
        onAppRequested: (id) => root.launchApp(id)
        onSpotlightRequested: root.openSpotlight()
    }

    // ------------------------------------------------------------ apps
    Item {
        id: appHost
        objectName: "appHost"
        anchors.fill: parent
        z: 2

        Repeater {
            id: appRepeater
            model: sys.appsCatalog

            delegate: Item {
                id: appSlot
                property string appId: modelData.id
                property alias loadedApp: appLoader.item
                readonly property bool shown: root.activeApp === appSlot.appId
                                              && !root.locked && !root.overlayOpen
                property real reveal: appSlot.shown ? 1 : 0
                // The page rises into place while it fades: the same 10 px
                // travel as the launcher, so the shell has one motion voice.
                property real rise: (1 - appSlot.reveal) * 10
                x: 0
                y: root.contentTop + appSlot.rise
                width: root.width
                height: (root.keyboardOpen ? root.height - keyboard.height : root.height - root.hiH) - root.contentTop

                Behavior on reveal {
                    NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic }
                }

                Loader {
                    id: appLoader
                    anchors.fill: parent
                    active: root.openedApps.indexOf(appSlot.appId) >= 0
                    visible: appSlot.reveal > 0.01
                    opacity: appSlot.reveal
                    scale: 0.975 + 0.025 * appSlot.reveal
                    transformOrigin: Item.Center
                    asynchronous: true
                    source: (active && sys.appSource(appSlot.appId) !== "")
                        ? sys.appSource(appSlot.appId) : ""

                    onLoaded: {
                        item.objectName = appSlot.appId + "App"
                        root.applyPendingSettings()
                    }

                    Connections {
                        target: appLoader.item
                        ignoreUnknownSignals: true
                        function onBackRequested() { root.goHome() }
                        function onAppRequested(id) { root.launchApp(id) }
                        function onInputFocus(field) { root.bindInput(field) }
                        function onDismissKeyboard() { root.hideKeyboard() }
                    }
                }

                // Async loaders need a visible placeholder: the gradient tile
                // keeps the 320x480 shell from flashing black on first launch.
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    visible: appLoader.active && !appLoader.item
                    LoadingSpinner {
                        anchors.centerIn: parent
                        running: parent.visible
                    }
                }
            }
        }
    }

    StatusBar {
        id: statusBar
        x: 0
        y: 0
        width: root.width
        z: 12
        visible: !root.locked && !root.overlayOpen
        onCcRequested: root.openCurtain("cc")
        onNcRequested: root.openCurtain("nc")
    }

    // Discreet Safe Mode banner; the rest of the shell keeps working.
    Rectangle {
        x: 0
        y: root.sbH
        width: root.width
        height: 34
        z: 38
        visible: root.safeModeActive && !root.locked && !root.onboardingVisible && !root.overlayOpen
        color: Qt.rgba(0.26, 0.17, 0.06, 0.96)

        Row {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 6
            spacing: 6

            Icon {
                name: "shield"
                size: 16
                color: theme.orange
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                width: 146
                anchors.verticalCenter: parent.verticalCenter
                text: "Modo Seguro ativo"
                color: theme.text
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            Rectangle {
                width: 128
                height: 44
                anchors.verticalCenter: parent.verticalCenter
                radius: theme.radius
                color: theme.orange

                Text {
                    anchors.centerIn: parent
                    text: "Sair do Safe Mode"
                    color: "#FFFFFF"
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (typeof sys.rebootSafeMode === "function")
                            sys.rebootSafeMode()
                        root.showToast("Reiniciando em modo normal…")
                    }
                    Accessible.name: "Sair do Modo Seguro"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: parent.visible
                }
            }
        }
    }

    // ------------------------------------------------------------ curtains
    ControlCenter {
        id: controlCenter
        x: 0
        y: 0
        width: root.width
        height: root.height
        z: 40
        open: root.ccOpen
        onCloseRequested: root.ccOpen = false
        onPowerRequested: (name) => {
            root.ccOpen = false
            root.powerOpen = true
        }
        onAppRequested: (id) => {
            root.closeCurtains()
            root.launchApp(id)
        }
        onSettingsRequested: (section) => {
            root.closeCurtains()
            root.openSettingsSection(section)
        }
    }

    NotificationCenter {
        id: notificationCenter
        x: 0
        y: 0
        width: root.width
        height: root.height
        z: 41
        open: root.ncOpen
        onCloseRequested: root.ncOpen = false
        onAppRequested: (id) => {
            root.ncOpen = false
            root.launchApp(id)
        }
        onUpdateActionRequested: (notifId, action) => {
            root.updateActionNotifId = notifId
            root.updateActionKind = action
            updateActionConfirm.titleText = action === "dismiss"
                ? "Descartar atualização?"
                : "Aplicar ArchyOS Update?"
            updateActionConfirm.messageText = action === "dismiss"
                ? "A atualização baixada será removida. Nada será instalado."
                : "ArchyOS UI e ArchyOS System serão atualizados. O sistema pode reiniciar."
            updateActionConfirm.confirmLabel = action === "dismiss" ? "Descartar" : "Aplicar"
            updateActionConfirm.confirmName = action === "dismiss" ? "DISCARD" : "APPLY"
            updateActionConfirm.destructive = action === "dismiss"
            updateActionConfirm.open = true
        }
    }

    PowerDialog {
        id: updateActionConfirm
        anchors.fill: parent
        z: 61
        onAction: (name) => {
            updateActionConfirm.open = false
            root.ncOpen = false
            if (name === "APPLY")
                sys.applyPendingUpdates()
            else if (name === "DISCARD")
                sys.discardPendingUpdates()
        }
        onDismissed: updateActionConfirm.open = false
    }

    AppSwitcher {
        id: appSwitcher
        anchors.fill: parent
        z: 42
        open: root.switcherOpen
        onCloseRequested: root.switcherOpen = false
        onAppRequested: (id) => {
            root.switcherOpen = false
            root.launchApp(id)
        }
        onAppClosed: (id) => root.closeApp(id)
    }

    // --------------------------------------------------------- spotlight
    Spotlight {
        id: spotlight
        x: 0
        y: 0
        width: root.width
        height: root.height
        z: 47
        open: root.spotlightOpen
        onCloseRequested: root.closeSpotlight()
        onAppRequested: (id) => {
            root.spotlightOpen = false
            root.launchApp(id)
        }
        onSettingsRequested: (section) => {
            root.spotlightOpen = false
            root.openSettingsSection(section)
        }
        onInputFocus: (field) => root.bindInput(field)
        onDismissKeyboard: root.hideKeyboard()
    }

    // ------------------------------------------------------- bottom rail
    // Explicit buttons only.  No swipe, no long press, no pen shortcuts.
    Item {
        id: bottomRail
        x: 0
        y: root.height - root.hiH
        width: root.width
        height: root.hiH
        z: 45
        visible: !root.locked && !root.overlayOpen && !root.keyboardOpen

        Rectangle {
            anchors.fill: parent
            color: theme.surface
        }
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: theme.hairline
            opacity: 0.7
        }
        Rectangle {
            x: 0
            y: 0
            width: 2
            height: 16
            color: theme.primary
        }

        Row {
            anchors.fill: parent

            Repeater {
                model: [
                    { label: "Início", glyph: "grid", action: "home" },
                    { label: "Buscar", glyph: "search", action: "search" },
                    { label: "Tarefas", glyph: "apps", action: "tasks" },
                    { label: "Avisos", glyph: "bell", action: "alerts" }
                ]

                delegate: Item {
                    width: root.width / 4
                    height: root.hiH

                    Rectangle {
                        x: 4
                        y: 3
                        width: parent.width - 8
                        height: 34
                        radius: theme.radius
                        color: railPress.pressed ? theme.press : "transparent"
                        border.width: 1
                        border.color: railPress.pressed ? theme.primary : "transparent"

                        Icon {
                            x: 5
                            anchors.verticalCenter: parent.verticalCenter
                            name: modelData.glyph
                            size: 14
                            color: theme.primary
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            text: modelData.label
                            color: theme.text
                            font.pixelSize: 9
                            font.bold: true
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: 0.4
                        }
                    }

                    MouseArea {
                        id: railPress
                        anchors.fill: parent
                        onClicked: root.bottomAction(modelData.action)
                        Accessible.name: modelData.label
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: bottomRail.visible
                        Keys.onReturnPressed: root.bottomAction(modelData.action)
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ keyboard
    Keyboard {
        id: keyboard
        objectName: "keyboard"
        width: root.width
        z: root.onboardingVisible ? 115 : 30
        appId: root.activeApp
        target: root.textTarget
        visible: root.keyboardOpen || y < root.height
        y: root.keyboardOpen ? root.height - keyboard.height : root.height + 6

        Behavior on y {
            NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic }
        }

        onKeyText: (text) => root.insertText(text)
        onBackspace: root.backspaceText()
        onEnter: root.enterPressed()
        onHideRequested: root.hideKeyboard()
    }

    PowerDialog {
        anchors.fill: parent
        z: 60
        open: root.powerOpen
        onAction: (name) => {
            root.powerOpen = false
            if (name === "LOCK")
                root.lockNow()
            else
                sys.powerAction(name)
        }
        onDismissed: root.powerOpen = false
    }

    // ------------------------------------------------------- onboarding
    Loader {
        id: onboardingLoader
        anchors.fill: parent
        z: 110
        active: root.onboardingVisible
        source: "apps/Onboarding.qml"

        onLoaded: item.objectName = "onboarding"

        Connections {
            target: onboardingLoader.item
            ignoreUnknownSignals: true
            function onFinished() { root.finishOnboarding() }
            function onSkipped() {
                root.onboardingVisible = false
                root.showToast("Configuração inicial pulada")
            }
            function onInputFocus(field) { root.bindInput(field) }
            function onDismissKeyboard() { root.hideKeyboard() }
        }
    }

    Binding {
        target: onboardingLoader.item
        property: "bottomInset"
        value: root.keyboardOpen ? keyboard.height : 0
        when: onboardingLoader.item
    }

    // ------------------------------------------------------------ lock
    LockScreen {
        id: lockScreen
        objectName: "lockScreen"
        width: root.width
        height: (lockScreen.typing && root.keyboardOpen)
            ? root.height - keyboard.height
            : root.height
        z: 100
        y: root.locked ? 0 : -root.height
        visible: root.locked || y > -root.height + 1

        Behavior on y {
            NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic }
        }

        onUnlocked: {
            root.hideKeyboard()
            root.locked = false
        }
        onInputFocus: (field) => root.bindInput(field)
        onDismissKeyboard: root.hideKeyboard()
    }

    Rectangle {
        anchors.fill: parent
        z: 105
        color: "#000000"
        opacity: (100 - sys.brightness) / 100 * 0.5
        Behavior on opacity { NumberAnimation { duration: root.animMs } }
    }

    Rectangle {
        id: toast
        z: 120
        width: Math.min(root.width - 40, 250)
        height: 40
        radius: theme.radius
        color: Qt.rgba(0.055, 0.062, 0.074, 0.98)
        border.width: 1
        border.color: theme.hairline
        anchors.horizontalCenter: parent.horizontalCenter
        y: (root.keyboardOpen ? root.height - keyboard.height : root.height - root.hiH) - 46
           + (root.toastVisible ? 0 : 10)
        opacity: root.toastVisible ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: root.animMs }
        }
        Behavior on y {
            NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic }
        }

        Text {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            text: root.toastText
            color: theme.text
            font.pixelSize: 12
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }

        Rectangle {
            x: 0
            y: 8
            width: 2
            height: toast.height - 16
            color: theme.primary
        }
    }

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.toastVisible = false
    }
}
