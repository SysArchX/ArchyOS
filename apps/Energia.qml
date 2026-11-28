import QtQuick
import "../ui"

// Archy OS Energia: brightness, volume, thermal state and power actions.
Item {
    id: energy
    objectName: "energyApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    function goBack() {
        energy.backRequested()
    }

    function confirmPower(name, label, message, destructive) {
        powerConfirm.titleText = "Confirmar " + label.toLowerCase() + "?"
        powerConfirm.messageText = message
        powerConfirm.confirmLabel = label
        powerConfirm.confirmName = name
        powerConfirm.destructive = destructive
        powerConfirm.open = true
    }

    ArchyPage {
        anchors.fill: parent
        largeTitle: "Energia"
        backLabel: "Início"
        onBackRequested: energy.backRequested()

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

                Row {
                    width: parent.width
                    spacing: 8

                    Rectangle {
                        width: (column.width - 8) / 2
                        height: 84
                        radius: theme.radius
                        color: theme.container

                        Text {
                            x: 12
                            y: 10
                            text: "Temperatura"
                            color: theme.outline
                            font.pixelSize: 11
                        }
                        Text {
                            x: 12
                            y: 26
                            text: Math.round(sys.temp) + "°C"
                            color: sys.temp > 75 ? theme.red : theme.text
                            font.pixelSize: 24
                            font.bold: true
                        }
                        Text {
                            x: 12
                            y: 60
                            text: sys.temp > 75 ? "Reforce a ventilação" : "Dentro do normal"
                            color: sys.temp > 75 ? theme.red : theme.green
                            font.pixelSize: 11
                        }
                    }

                    Rectangle {
                        width: (column.width - 8) / 2
                        height: 84
                        radius: theme.radius
                        color: theme.container

                        Text {
                            x: 12
                            y: 10
                            text: "Tempo ativo"
                            color: theme.outline
                            font.pixelSize: 11
                        }
                        Text {
                            x: 12
                            y: 26
                            text: sys.uptimeText
                            color: theme.text
                            font.pixelSize: 18
                            font.bold: true
                        }
                        Text {
                            x: 12
                            y: 60
                            text: sys.ecoMode ? "Modo economia" : "Desempenho"
                            color: sys.ecoMode ? theme.green : theme.outline
                            font.pixelSize: 11
                        }
                    }
                }

                ArchyGroup {
                    header: "Tela"

                    Item {
                        width: parent.width
                        height: 58

                        Icon {
                            x: 14
                            y: 14
                            name: "sun"
                            size: 17
                            color: theme.text
                        }

                        ArchySlider {
                            x: 44
                            y: 2
                            width: parent.width - 62
                            value: sys.brightness
                            onMoved: (v) => sys.setBrightness(v)
                        }
                        Text {
                            x: 44
                            y: 34
                            text: "Brilho " + sys.brightness + "%"
                            color: theme.outline
                            font.pixelSize: 11
                        }
                    }

                    Item {
                        width: parent.width
                        height: 58

                        Icon {
                            x: 14
                            y: 14
                            name: "speaker"
                            size: 17
                            color: theme.text
                        }

                        ArchySlider {
                            x: 44
                            y: 2
                            width: parent.width - 62
                            value: sys.volume
                            onMoved: (v) => sys.setVolume(v)
                        }
                        Text {
                            x: 44
                            y: 34
                            text: "Volume " + sys.volume + "% · " + sys.audioOutput
                            color: theme.outline
                            font.pixelSize: 11
                        }
                    }
                }

                ArchyGroup {
                    header: "Consumo"
                    footer: "Economia reduz animações e a frequência de amostragem do monitor."

                    ArchyRow {
                        glyph: "leaf"
                        glyphColor: theme.green
                        title: "Modo economia"
                        subtitle: sys.ecoMode ? "Ativo · menos animações" : "Desativado"
                        hasSwitch: true
                        checked: sys.ecoMode
                        onToggled: sys.toggleFeature("ECO")
                    }

                    ArchyRow {
                        glyph: "cpu"
                        glyphColor: theme.indigo
                        title: "Carga de CPU"
                        rightText: Math.round(sys.cpu) + "%"
                        divider: false
                    }
                }

                ArchyGroup {
                    header: "Energia do sistema"

                    ArchyRow {
                        glyph: "lock"
                        glyphColor: theme.blue
                        title: "Bloquear tela"
                        showChevron: true
                        onClicked: sys.powerAction("LOCK")
                    }

                    ArchyRow {
                        glyph: "refresh"
                        glyphColor: theme.orange
                        title: "Reiniciar"
                        showChevron: true
                        onClicked: energy.confirmPower("REBOOT", "Reiniciar",
                            "O sistema será reiniciado. Notes e ajustes salvos permanecem.", false)
                    }

                    ArchyRow {
                        glyph: "power"
                        glyphColor: theme.red
                        title: "Desligar"
                        danger: true
                        showChevron: true
                        divider: false
                        onClicked: energy.confirmPower("SHUTDOWN", "Desligar",
                            "O ArchyOS será desligado. Salve seu trabalho antes de continuar.", true)
                    }
                }
            }
        }
    }

    PowerDialog {
        id: powerConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            powerConfirm.open = false
            sys.powerAction(name)
        }
        onDismissed: powerConfirm.open = false
    }
}
