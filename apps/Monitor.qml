import QtQuick
import "../ui"

// Archy OS Monitor: stat tiles, live charts and storage cards.
Item {
    id: monitor
    objectName: "monitorApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    function goBack() {
        monitor.backRequested()
    }

    ArchyPage {
        anchors.fill: parent
        largeTitle: "Monitor"
        backLabel: "Início"
        onBackRequested: monitor.backRequested()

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

                    Repeater {
                        model: [
                            { label: "CPU", value: Math.round(sys.cpu) + "%", glyph: "cpu", tint: theme.indigo },
                            { label: "Temp", value: Math.round(sys.temp) + "°", glyph: "thermometer", tint: theme.orange },
                            { label: "RAM", value: Math.round(sys.ramPct) + "%", glyph: "server", tint: theme.green }
                        ]

                        delegate: Rectangle {
                            width: (column.width - 16) / 3
                            height: 78
                            radius: theme.radius
                            color: theme.container

                            Rectangle {
                                x: 10
                                y: 10
                                width: 22
                                height: 22
                                radius: theme.radius
                                color: modelData.tint

                                Icon {
                                    anchors.centerIn: parent
                                    name: modelData.glyph
                                    size: 12
                                    color: "#FFFFFF"
                                }
                            }

                            Text {
                                x: 10
                                y: 38
                                text: modelData.value
                                color: theme.text
                                font.pixelSize: 17
                                font.bold: true
                            }

                            Text {
                                x: 10
                                y: 59
                                text: modelData.label
                                color: theme.outline
                                font.pixelSize: 9
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 104
                    radius: theme.radius
                    color: theme.container

                    Text {
                        x: 12
                        y: 10
                        text: "Uso de CPU"
                        color: theme.subtext
                        font.pixelSize: 10
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        y: 7
                        text: sys.cpu.toFixed(1) + "%"
                        color: theme.indigo
                        font.pixelSize: 14
                        font.bold: true
                    }

                    SparkChart {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 12
                        height: 60
                        values: sys.cpuHistory
                        maxValue: 100
                        lineColor: theme.indigo
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 104
                    radius: theme.radius
                    color: theme.container

                    Text {
                        x: 12
                        y: 10
                        text: "Temperatura do SoC"
                        color: theme.subtext
                        font.pixelSize: 10
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        y: 7
                        text: sys.temp.toFixed(1) + "°C"
                        color: theme.orange
                        font.pixelSize: 14
                        font.bold: true
                    }

                    SparkChart {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 12
                        height: 60
                        values: sys.tempHistory
                        minValue: 30
                        maxValue: 85
                        lineColor: theme.orange
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 112
                    radius: theme.radius
                    color: theme.container

                    Text {
                        x: 12
                        y: 10
                        text: "Memória RAM"
                        color: theme.subtext
                        font.pixelSize: 10
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        y: 9
                        text: sys.ramText
                        color: theme.outline
                        font.pixelSize: 9
                    }

                    Text {
                        x: 12
                        y: 28
                        text: Math.round(sys.ramPct) + "%"
                        color: theme.text
                        font.pixelSize: 18
                        font.bold: true
                    }

                    UsageBar {
                        x: 62
                        y: 37
                        width: parent.width - 74
                        value: sys.ramPct
                        barColor: theme.green
                    }

                    SparkChart {
                        x: 12
                        y: 58
                        width: parent.width - 24
                        height: 44
                        values: sys.ramHistory
                        maxValue: 100
                        lineColor: theme.green
                    }
                }

                Row {
                    width: parent.width

                    Text {
                        text: "Armazenamento"
                        color: theme.text
                        font.pixelSize: 12
                        font.bold: true
                    }
                    Item { width: parent.width - 176; height: 1 }
                    Text {
                        text: "ativo há " + sys.uptimeText
                        color: theme.outline
                        font.pixelSize: 9
                    }
                }

                Repeater {
                    model: sys.storages

                    delegate: Rectangle {
                        width: column.width
                        height: 96
                        radius: theme.radius
                        color: theme.container

                        Rectangle {
                            x: 10
                            y: 10
                            width: 24
                            height: 24
                            radius: theme.radius
                            color: modelData.name.indexOf("USB") >= 0 ? theme.teal : theme.blue

                            Icon {
                                anchors.centerIn: parent
                                name: modelData.name.indexOf("USB") >= 0 ? "usb" : "files"
                                size: 13
                                color: "#FFFFFF"
                            }
                        }

                        Text {
                            x: 42
                            y: 12
                            text: modelData.name
                            color: theme.text
                            font.pixelSize: 11
                            font.bold: true
                            width: parent.width - 96
                            elide: Text.ElideRight
                        }
                        Text {
                            x: 42
                            y: 26
                            text: modelData.mount
                            color: theme.outline
                            font.pixelSize: 8
                            width: parent.width - 96
                            elide: Text.ElideMiddle
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            y: 13
                            text: Math.round(modelData.pct) + "%"
                            color: theme.text
                            font.pixelSize: 12
                            font.bold: true
                        }

                        UsageBar {
                            x: 12
                            y: 44
                            width: parent.width - 24
                            value: modelData.pct
                            barColor: modelData.pct > 85 ? theme.red : theme.blue
                        }

                        SparkChart {
                            x: 12
                            y: 54
                            width: parent.width - 24
                            height: 24
                            values: modelData.name.indexOf("USB") >= 0 ? sys.usbHistory : sys.sdHistory
                            minValue: 0
                            maxValue: 100
                            lineColor: modelData.name.indexOf("USB") >= 0 ? theme.teal : theme.blue
                        }

                        Text {
                            x: 12
                            y: 80
                            text: modelData.text + " · " + modelData.free.toFixed(1) + " GB livres"
                            color: theme.subtext
                            font.pixelSize: 8
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 30
                    radius: theme.radius
                    color: theme.container

                    Text {
                        anchors.centerIn: parent
                        text: sys.extPresent ? "Armazenamento USB montado em /media" : "Nenhum armazenamento USB montado"
                        color: theme.outline
                        font.pixelSize: 9
                    }
                }
            }
        }
    }
}
