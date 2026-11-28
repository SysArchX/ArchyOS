import QtQuick

// iOS 18 Control Center, pulled from the top right corner.
Item {
    id: cc

    signal closeRequested()
    signal powerRequested(string name)
    signal appRequested(string id)
    signal settingsRequested(string section)

    property bool open: false
    readonly property int animMs: sys.ecoMode ? 90 : 260

    function toggleCircle(key) {
        sys.toggleFeature(key)
    }

    function circleOn(key) {
        if (key === "WIFI") return sys.wifiOn
        if (key === "BT") return sys.btOn
        if (key === "HOTSPOT") return sys.hotspotOn
        return sys.sshOn
    }

    // Kept visible while the exit animation is still running.
    opacity: cc.open ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: cc.animMs; easing.type: Easing.OutCubic } }

    Rectangle {
        id: panel
        width: parent.width
        height: parent.height + 40
        y: cc.open ? 0 : -height
        radius: 38
        color: theme.curtain
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.06)

        Behavior on y {
            NumberAnimation { duration: cc.animMs; easing.type: Easing.OutCubic }
        }

        MouseArea { anchors.fill: parent }

        Rectangle {
            id: grabber
            width: 38
            height: 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.30)
            anchors.horizontalCenter: parent.horizontalCenter
            y: 8
        }

        // ------------------------------------------------------ top row
        Rectangle {
            id: connectivity
            x: 16
            y: 26
            width: 152
            height: 148
            radius: 24
            color: Qt.rgba(1, 1, 1, 0.09)

            Grid {
                anchors.centerIn: parent
                columns: 2
                spacing: 12

                // Static model: toggles only rebind the delegate, they never
                // destroy and recreate the four circles.
                Repeater {
                model: [
                    { key: "WIFI", glyph: "wifi", tint: theme.blue, label: "Wi-Fi" },
                    { key: "BT", glyph: "bluetooth", tint: theme.blue, label: "Bluetooth" },
                    { key: "HOTSPOT", glyph: "hotspot", tint: theme.green, label: "Hotspot" },
                    { key: "SSH", glyph: "terminal", tint: theme.indigo, label: "SSH" }
                ]

                delegate: Item {
                    id: circle
                    property bool on: cc.circleOn(modelData.key)
                    width: 58
                    height: 58
                    scale: circlePress.pressed ? 0.92 : 1

                    Behavior on scale {
                        NumberAnimation { duration: cc.animMs / 2; easing.type: Easing.OutCubic }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 29
                        color: circle.on ? modelData.tint : Qt.rgba(1, 1, 1, 0.16)
                        Behavior on color { ColorAnimation { duration: cc.animMs / 2 } }
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: modelData.glyph
                        size: 22
                        color: "#FFFFFF"
                    }

                    MouseArea {
                        id: circlePress
                        anchors.fill: parent
                        onClicked: cc.toggleCircle(modelData.key)
                        Accessible.name: modelData.label
                        Accessible.role: Accessible.Button
                        Accessible.checked: circle.on
                        activeFocusOnTab: cc.open
                        Keys.onReturnPressed: cc.toggleCircle(modelData.key)
                    }
                }
                }
            }
        }

        VerticalSlider {
            id: brightness
            x: 176
            y: 26
            width: 60
            height: 148
            value: sys.brightness
            glyph: "sun"
            onMoved: (v) => sys.setBrightness(v)
        }

        VerticalSlider {
            id: volume
            x: 244
            y: 26
            width: 60
            height: 148
            value: sys.volume
            glyph: "speaker"
            onMoved: (v) => sys.setVolume(v)
        }

        // -------------------------------------------------- sharing tile
        Rectangle {
            id: shareTile
            x: 16
            y: 184
            width: parent.width - 32
            height: 54
            radius: 18
            color: sys.httpShareOn ? Qt.rgba(0.04, 0.52, 1.0, 0.22) : Qt.rgba(1, 1, 1, 0.09)

            Rectangle {
                id: shareIcon
                x: 10
                width: 34
                height: 34
                radius: 10
                anchors.verticalCenter: parent.verticalCenter
                color: sys.httpShareOn ? theme.blue : Qt.rgba(1, 1, 1, 0.16)

                Icon {
                    anchors.centerIn: parent
                    name: "share"
                    size: 17
                    color: "#FFFFFF"
                }
            }

            Column {
                x: 54
                width: parent.width - 70
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    text: "Compartilhamento Web"
                    color: theme.text
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    text: sys.httpShareOn ? sys.shareUrl : "Servidor HTTP parado"
                    color: theme.subtext
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    width: parent.width
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: sys.toggleFeature("HTTP")
                Accessible.name: "Compartilhamento Web"
                Accessible.role: Accessible.Switch
                Accessible.checked: sys.httpShareOn
                activeFocusOnTab: cc.open
            }
        }

        // --------------------------------------------------- power row
        Row {
            id: powerRow
            x: 16
            y: 246
            spacing: 8

            Repeater {
            model: [
                { name: "LOCK", glyph: "lock", label: "Bloquear", tint: Qt.rgba(1, 1, 1, 0.09), icon: "#FFFFFF" },
                { name: "REBOOT", glyph: "refresh", label: "Reiniciar", tint: Qt.rgba(1, 1, 1, 0.09), icon: "#FFD60A" },
                { name: "SHUTDOWN", glyph: "power", label: "Desligar", tint: Qt.rgba(1, 0.27, 0.23, 0.20), icon: "#FF453A" }
            ]

            delegate: Rectangle {
                width: (cc.width - 48) / 3
                height: 52
                radius: 16
                color: modelData.tint

                Column {
                    anchors.centerIn: parent
                    spacing: 3

                    Icon {
                        name: modelData.glyph
                        size: 17
                        color: modelData.icon
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Text {
                        text: modelData.label
                        color: theme.text
                        font.pixelSize: 11
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (modelData.name === "LOCK")
                            sys.powerAction("LOCK")
                        else
                            cc.powerRequested(modelData.name)
                    }
                    Accessible.name: modelData.label
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: cc.open
                    Keys.onReturnPressed: {
                        if (modelData.name === "LOCK") sys.powerAction("LOCK")
                        else cc.powerRequested(modelData.name)
                    }
                }
            }
            }
        }

        // --------------------------------------------------- status card
        Rectangle {
            id: infoCard
            x: 16
            y: 306
            width: parent.width - 32
            height: 44
            radius: 14
            color: Qt.rgba(1, 1, 1, 0.07)

            Icon {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                name: "wifi"
                size: 13
                color: theme.subtext
            }

            Text {
                x: 32
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 76
                text: (sys.wifiOn ? sys.ssid : "Wi-Fi desligado") + "  ·  " + sys.ip
                color: theme.subtext
                font.pixelSize: 11
                elide: Text.ElideRight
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
                onClicked: cc.settingsRequested("wifi")
                Accessible.name: "Abrir ajustes de Wi-Fi"
                Accessible.role: Accessible.Button
                activeFocusOnTab: cc.open
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 358
            text: "Deslize para cima ou toque aqui para fechar"
            color: theme.subtext
            font.pixelSize: 11

            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                onClicked: cc.closeRequested()
                Accessible.name: "Fechar Centro de Controle"
                Accessible.role: Accessible.Button
                activeFocusOnTab: cc.open
            }
        }

        MouseArea {
            id: swipeClose
            x: 0
            y: 380
            width: parent.width
            height: parent.height - 380
            property real startY: 0

            onPressed: (mouse) => startY = mouse.y
            onReleased: (mouse) => {
                if (startY - mouse.y > 30)
                    cc.closeRequested()
            }
        }
    }
}
