import QtQuick

// Archy OS Control Center: solid graphite panels, square controls and one
// accent rail.  Opened by the Controles button in the status rail.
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

    opacity: cc.open ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: cc.animMs; easing.type: Easing.OutCubic } }

    Rectangle {
        id: panel
        width: parent.width
        height: parent.height + 40
        y: cc.open ? 0 : -height
        radius: theme.radius
        color: theme.surface
        border.width: 1
        border.color: theme.border

        Behavior on y {
            NumberAnimation { duration: cc.animMs; easing.type: Easing.OutCubic }
        }

        MouseArea { anchors.fill: parent }

        Rectangle {
            x: 0
            y: 0
            width: 3
            height: parent.height
            color: theme.primary
            opacity: 0.85
        }

        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.top: parent.top
            anchors.topMargin: 12
            width: 62
            height: 30
            radius: theme.radius
            color: ccClosePress.pressed ? theme.high : theme.container
            border.width: 1
            border.color: theme.border

            Text {
                anchors.centerIn: parent
                text: "Fechar"
                color: theme.primary
                font.pixelSize: 11
                font.bold: true
            }
            MouseArea {
                id: ccClosePress
                anchors.fill: parent
                onClicked: cc.closeRequested()
                Accessible.name: "Fechar controles"
                Accessible.role: Accessible.Button
                activeFocusOnTab: cc.open
                Keys.onReturnPressed: cc.closeRequested()
            }
        }

        Text {
            x: 16
            y: 14
            text: "Controles"
            color: theme.text
            font.pixelSize: 14
            font.bold: true
        }
        Text {
            x: 16
            y: 70
            text: sys.hostname
            color: theme.outline
            font.pixelSize: 11
        }

        // ------------------------------------------------------ top row
        Rectangle {
            id: connectivity
            x: 16
            y: 92
            width: 152
            height: 156
            radius: theme.radius
            color: theme.container
            border.width: 1
            border.color: theme.border

            Grid {
                anchors.centerIn: parent
                columns: 2
                spacing: 8

                Repeater {
                    model: [
                        { key: "WIFI", glyph: "wifi", tint: theme.primary, label: "Wi-Fi" },
                        { key: "BT", glyph: "bluetooth", tint: theme.teal, label: "Bluetooth" },
                        { key: "HOTSPOT", glyph: "hotspot", tint: theme.green, label: "Hotspot" },
                        { key: "SSH", glyph: "terminal", tint: theme.blue, label: "SSH" }
                    ]

                    delegate: Item {
                        id: tile
                        property bool on: cc.circleOn(modelData.key)
                        width: 64
                        height: 68

                        Rectangle {
                            anchors.fill: parent
                            radius: theme.radius
                            color: tile.on ? modelData.tint : theme.high
                            border.width: 1
                            border.color: theme.border
                            Behavior on color { ColorAnimation { duration: cc.animMs / 2 } }
                        }

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 12
                            name: modelData.glyph
                            size: 20
                            color: "#FFFFFF"
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 8
                            text: modelData.label
                            color: "#FFFFFF"
                            font.pixelSize: 9
                            font.bold: true
                        }

                        MouseArea {
                            id: tilePress
                            anchors.fill: parent
                            onClicked: cc.toggleCircle(modelData.key)
                            Accessible.name: modelData.label
                            Accessible.role: Accessible.Button
                            Accessible.checked: tile.on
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
            y: 92
            width: 60
            height: 156
            value: sys.brightness
            glyph: "sun"
            onMoved: (v) => sys.setBrightness(v)
        }

        VerticalSlider {
            id: volume
            x: 244
            y: 92
            width: 60
            height: 156
            value: sys.volume
            glyph: "speaker"
            onMoved: (v) => sys.setVolume(v)
        }

        // -------------------------------------------------- sharing tile
        Rectangle {
            id: shareTile
            x: 16
            y: 256
            width: parent.width - 32
            height: 58
            radius: theme.radius
            color: theme.container
            border.width: 1
            border.color: sys.httpShareOn ? theme.primary : theme.border

            Rectangle {
                x: 10
                width: 36
                height: 36
                radius: theme.radius
                anchors.verticalCenter: parent.verticalCenter
                color: sys.httpShareOn ? theme.primary : theme.high

                Icon {
                    anchors.centerIn: parent
                    name: "share"
                    size: 17
                    color: "#FFFFFF"
                }
            }

            Column {
                x: 56
                width: parent.width - 72
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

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
            y: 324
            spacing: 8

            Repeater {
                model: [
                    { name: "LOCK", glyph: "lock", label: "Bloquear", tint: theme.container, icon: theme.text },
                    { name: "REBOOT", glyph: "refresh", label: "Reiniciar", tint: theme.container, icon: theme.primary },
                    { name: "SHUTDOWN", glyph: "power", label: "Desligar", tint: Qt.rgba(theme.red.r, theme.red.g, theme.red.b, 0.20), icon: theme.red }
                ]

                delegate: Rectangle {
                    width: (cc.width - 48) / 3
                    height: 56
                    radius: theme.radius
                    color: modelData.tint
                    border.width: 1
                    border.color: theme.border

                    Column {
                        anchors.centerIn: parent
                        spacing: 4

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
            y: 392
            width: parent.width - 32
            height: 48
            radius: theme.radius
            color: theme.container
            border.width: 1
            border.color: theme.border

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
    }
}
