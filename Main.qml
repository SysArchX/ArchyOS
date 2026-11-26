import QtQuick
import QtQuick.Window
import "ui"

// ArchyOS shell: iOS 18 dark, 320x480 portrait, gesture driven.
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

    readonly property int sbH: 26
    readonly property int hiH: 22
    readonly property int animMs: sys.ecoMode ? 110 : 240

    property bool locked: true
    property string activeApp: ""
    property var openedApps: []
    property bool ccOpen: false
    property bool ncOpen: false
    property bool switcherOpen: false
    property bool powerOpen: false
    property bool keyboardOpen: false
    property var textTarget: null
    property string toastText: ""
    property bool toastVisible: false

    readonly property bool overlayOpen: ccOpen || ncOpen || switcherOpen || powerOpen

    function appItem(id) {
        for (var i = 0; i < appRepeater.count; i++) {
            var loader = appRepeater.itemAt(i)
            if (loader && loader.appId === id)
                return loader.item
        }
        return null
    }

    function appMeta(id) {
        var list = sys.appsCatalog
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id)
                return list[i]
        return { "id": id, "name": id, "icon": "grid", "tint": "#0A84FF" }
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

    // Hardware back / escape: unwind one layer at a time.
    function goBack() {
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
    }

    Wallpaper {
        anchors.fill: parent
        z: 0
    }

    // ------------------------------------------------------------ home
    HomeScreen {
        id: home
        x: 0
        y: root.sbH
        width: root.width
        height: root.height - root.sbH - root.hiH
        z: 1
        visible: !root.locked && root.activeApp === "" && !root.overlayOpen
        onAppRequested: (id) => root.launchApp(id)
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

            delegate: Loader {
                id: appLoader
                property string appId: modelData.id
                active: root.openedApps.indexOf(appId) >= 0
                visible: root.activeApp === appId && !root.locked && !root.overlayOpen
                x: 0
                y: root.sbH
                width: root.width
                height: (root.keyboardOpen ? root.height - keyboard.height : root.height - root.hiH) - root.sbH
                asynchronous: false
                source: active ? sys.appSource(appId) : ""

                onLoaded: item.objectName = appId + "App"

                Connections {
                    target: appLoader.item
                    ignoreUnknownSignals: true
                    function onBackRequested() { root.goHome() }
                    function onInputFocus(field) { root.bindInput(field) }
                    function onDismissKeyboard() { root.hideKeyboard() }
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
    }

    // -------------------------------------------------- top edge gesture
    Item {
        id: topGestures
        x: 0
        y: 0
        width: root.width
        height: 32
        z: 14
        enabled: !root.locked && !root.overlayOpen

        property real startY: 0
        property string kind: ""

        MouseArea {
            x: 0
            width: parent.width / 2
            height: parent.height
            onPressed: (mouse) => {
                topGestures.startY = mouse.y
                topGestures.kind = "nc"
                root.hideKeyboard()
                Qt.inputMethod.hide()
            }
            onPositionChanged: (mouse) => {
                if (mouse.y - topGestures.startY > 34)
                    root.openCurtain("nc")
            }
            onReleased: {
                if (mouse.y - topGestures.startY > 12 && topGestures.kind === "nc")
                    root.openCurtain("nc")
            }
        }

        MouseArea {
            x: parent.width / 2
            width: parent.width / 2
            height: parent.height
            onPressed: (mouse) => {
                topGestures.startY = mouse.y
                topGestures.kind = "cc"
                root.hideKeyboard()
                Qt.inputMethod.hide()
            }
            onPositionChanged: (mouse) => {
                if (mouse.y - topGestures.startY > 34)
                    root.openCurtain("cc")
            }
            onReleased: {
                if (mouse.y - topGestures.startY > 12 && topGestures.kind === "cc")
                    root.openCurtain("cc")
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
        visible: root.ccOpen
        onCloseRequested: root.ccOpen = false
        onPowerRequested: (name) => {
            root.ccOpen = false
            root.powerOpen = true
        }
        onAppRequested: (id) => {
            root.closeCurtains()
            root.launchApp(id)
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
        visible: root.ncOpen
        onCloseRequested: root.ncOpen = false
        onAppRequested: (id) => {
            root.ncOpen = false
            root.launchApp(id)
        }
    }

    AppSwitcher {
        id: appSwitcher
        anchors.fill: parent
        z: 42
        open: root.switcherOpen
        visible: root.switcherOpen
        onCloseRequested: root.switcherOpen = false
        onAppRequested: (id) => {
            root.switcherOpen = false
            root.launchApp(id)
        }
        onAppClosed: (id) => root.closeApp(id)
    }

    // ---------------------------------------------------- home indicator
    Item {
        id: homeBar
        x: 0
        y: root.height - root.hiH
        width: root.width
        height: root.hiH
        z: 45
        visible: !root.locked && !root.overlayOpen

        property real startY: 0
        property double startTime: 0

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            width: 100
            height: 4
            radius: 2
            color: "#FFFFFF"
            opacity: 0.92
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (root.keyboardOpen)
                    root.hideKeyboard()
                else
                    root.goHome()
            }
            onPressAndHold: root.openSwitcher()
            onPressed: (mouse) => {
                homeBar.startY = mouse.y
                homeBar.startTime = Date.now()
            }
            onReleased: (mouse) => {
                var dy = homeBar.startY - mouse.y
                if (dy > 22) {
                    var held = Date.now() - homeBar.startTime
                    if (held > 260)
                        root.openSwitcher()
                    else if (root.keyboardOpen)
                        root.hideKeyboard()
                    else
                        root.goHome()
                }
            }
        }
    }

    // ------------------------------------------------------------ keyboard
    Keyboard {
        id: keyboard
        objectName: "keyboard"
        width: root.width
        z: 30
        appId: root.activeApp
        target: root.textTarget
        visible: root.keyboardOpen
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
            NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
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
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    Rectangle {
        id: toast
        z: 120
        width: Math.min(root.width - 40, 250)
        height: 34
        radius: 17
        color: Qt.rgba(0.17, 0.17, 0.18, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.10)
        anchors.horizontalCenter: parent.horizontalCenter
        y: (root.keyboardOpen ? root.height - keyboard.height : root.height - root.hiH) - 46
        opacity: root.toastVisible ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: 160 }
        }

        Text {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            text: root.toastText
            color: "#FFFFFF"
            font.pixelSize: 10
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.toastVisible = false
    }
}
