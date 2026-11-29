import QtQuick

// Archy OS lock screen: date above a large clock, PIN dots and keypad.
Item {
    id: lock

    signal unlocked()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property bool typing: authOpen && sys.lockMode === "password"
    property bool authOpen: false
    property string entered: ""
    property bool pinError: false
    readonly property int animMs: sys.ecoMode ? 90 : 160

    function beginUnlock() {
        if (!sys.lockEnabled) {
            lock.unlocked()
            return
        }
        entered = ""
        pinError = false
        authOpen = true
    }

    function closeAuth() {
        authOpen = false
        entered = ""
        pinError = false
        lock.dismissKeyboard()
    }

    function pushDigit(digit) {
        if (!authOpen || sys.lockMode !== "pin" || entered.length >= 4)
            return
        pinError = false
        entered = entered + digit
        if (entered.length === 4)
            finishPin()
    }

    function finishPin() {
        if (sys.verifyCredential(lock.entered)) {
            lock.entered = ""
            lock.authOpen = false
            lock.unlocked()
        } else {
            lock.pinError = true
            lock.entered = ""
            dotsShake.start()
        }
    }

    function tryPassword() {
        if (sys.verifyCredential(passwordInput.text)) {
            passwordInput.text = ""
            authOpen = false
            lock.dismissKeyboard()
            lock.unlocked()
        } else {
            pinError = true
            passwordInput.text = ""
            dotsShake.start()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.30
    }

    // ------------------------------------------------------------- clock
    // Silkscreen block: accent caret, caps kicker, left-aligned time and a
    // hairline register under it.  Same grammar as the launcher plate.
    Item {
        id: clockBox
        x: 16
        y: 62
        width: lock.width - 32
        height: 150
        opacity: lock.authOpen ? 0 : 1

        Behavior on opacity {
            NumberAnimation { duration: lock.animMs }
        }

        Rectangle {
            x: 0
            y: 1
            width: 2
            height: 14
            color: theme.primary
        }

        Text {
            x: 10
            y: -2
            text: "ArchyOS"
            color: theme.primary
            font.pixelSize: theme.microSize
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.6
        }

        Text {
            x: -3
            y: 18
            text: sys.clock
            color: theme.text
            font.pixelSize: 62
            font.weight: Font.Light
            font.letterSpacing: -2.4
        }

        Rectangle {
            y: 104
            width: parent.width
            height: 1
            color: theme.hairline
            opacity: 0.7
        }

        Text {
            y: 112
            text: sys.dateStr
            color: theme.subtext
            font.pixelSize: 10
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.1
        }
    }

    // ------------------------------------------------------------- hint
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 372
        spacing: 8
        opacity: lock.authOpen ? 0 : 1

        Behavior on opacity {
            NumberAnimation { duration: lock.animMs }
        }

        Icon {
            name: sys.lockEnabled ? "lock" : "chevron-up"
            size: 14
            color: theme.primary
            anchors.horizontalCenter: parent.horizontalCenter
        }

        Text {
            text: !sys.lockEnabled
                ? "Deslize para cima para desbloquear"
                : (sys.lockMode === "pin" ? "Deslize para cima e digite o PIN" : "Deslize para cima e digite a senha")
            color: theme.text
            font.pixelSize: 10
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 0.8
            opacity: 0.9
            anchors.horizontalCenter: parent.horizontalCenter
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 5

            Text {
                text: sys.wifiOn ? sys.ssid : "Wi-Fi desligado"
                color: theme.text
                font.pixelSize: 11
                opacity: 0.6
            }
            Text {
                text: "·"
                color: theme.text
                font.pixelSize: 11
                opacity: 0.4
            }
            Text {
                text: sys.ip
                color: theme.text
                font.pixelSize: 11
                opacity: 0.6
            }
        }
    }

    MouseArea {
        id: swipeArea
        anchors.fill: parent
        z: -1
        enabled: !lock.authOpen
        property real startY: 0

        onPressed: (mouse) => startY = mouse.y
        onReleased: (mouse) => {
            if (startY - mouse.y > 45)
                lock.beginUnlock()
        }
    }

    // -------------------------------------------------------- credential
    Item {
        id: authLayer
        anchors.fill: parent
        visible: opacity > 0.01
        opacity: lock.authOpen ? 1 : 0

        Behavior on opacity {
            NumberAnimation { duration: lock.animMs }
        }

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)
        }

        Text {
            x: 24
            y: 18
            text: "Cancelar"
            color: theme.blue
            font.pixelSize: 13

            MouseArea {
                anchors.fill: parent
                anchors.margins: -14
                onClicked: lock.closeAuth()
                Accessible.name: "Cancelar desbloqueio"
                Accessible.role: Accessible.Button
                activeFocusOnTab: lock.authOpen
                Keys.onReturnPressed: lock.closeAuth()
            }
        }

        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 66
            name: "lock"
            size: 18
            color: theme.text
            opacity: 0.85
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 92
            text: sys.lockMode === "pin" ? "Digite o PIN" : "Digite a senha"
            color: theme.text
            font.pixelSize: 13
            font.bold: true
        }

        // PIN dots
        Row {
            id: dots
            visible: sys.lockMode === "pin"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 132
            spacing: 16
            x: 0

            Repeater {
                model: 4

                delegate: Rectangle {
                    width: 13
                    height: 13
                    radius: theme.radius
                    color: lock.entered.length > index ? theme.text : "transparent"
                    border.width: 1.4
                    border.color: theme.text
                }
            }

            SequentialAnimation {
                id: dotsShake
                NumberAnimation { target: dots; property: "x"; to: -8; duration: lock.animMs / 3 }
                NumberAnimation { target: dots; property: "x"; to: 8; duration: lock.animMs / 2 }
                NumberAnimation { target: dots; property: "x"; to: 0; duration: lock.animMs / 3 }
            }
        }

        Text {
            visible: lock.pinError
            anchors.horizontalCenter: parent.horizontalCenter
            y: 154
            text: "Credencial incorreta"
            color: theme.red
            font.pixelSize: 11
        }

        // Numeric keypad
        Grid {
            id: keypad
            visible: sys.lockMode === "pin"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 188
            columns: 3
            rowSpacing: 10
            columnSpacing: 20

            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "del"]

                delegate: Item {
                    width: 66
                    height: 60

                    Rectangle {
                        anchors.centerIn: parent
                        width: 58
                        height: 58
                        radius: theme.radius
                        color: keyMouse.pressed
                            ? Qt.rgba(1, 1, 1, 0.30)
                            : theme.press

                        Text {
                            visible: modelData !== "del" && modelData !== ""
                            anchors.centerIn: parent
                            text: modelData
                            color: theme.text
                            font.pixelSize: 24
                            font.weight: Font.Light
                        }

                        Icon {
                            visible: modelData === "del"
                            anchors.centerIn: parent
                            name: "backspace"
                            size: 20
                            color: theme.text
                        }
                    }

                    MouseArea {
                        id: keyMouse
                        anchors.fill: parent
                        onClicked: {
                            if (modelData === "del")
                                lock.entered = lock.entered.slice(0, -1)
                            else if (modelData !== "")
                                lock.pushDigit(modelData)
                        }
                    }
                }
            }
        }

        // Password field
        Column {
            visible: sys.lockMode !== "pin"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 148
            spacing: 10
            width: parent.width - 48

            Rectangle {
                width: parent.width
                height: 42
                radius: theme.radius
                color: theme.press

                TextInput {
                    id: passwordInput
                    objectName: "lockPassword"
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    color: theme.text
                    font.pixelSize: 13
                    echoMode: TextInput.Password
                    selectionColor: theme.blue
                    property var commit: function () { lock.tryPassword() }

                    onActiveFocusChanged: {
                        if (activeFocus)
                            lock.inputFocus(passwordInput)
                    }
                    onAccepted: lock.tryPassword()
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.blue

                Text {
                    anchors.centerIn: parent
                    text: "Desbloquear"
                    color: "#FFFFFF"
                    font.pixelSize: 13
                    font.bold: true
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: lock.tryPassword()
                }
            }
        }
    }
}
