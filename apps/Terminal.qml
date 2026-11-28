import QtQuick
import "../ui"

// Archy OS Terminal: dark panel, special keys and a single command field.
Item {
    id: term
    objectName: "terminalApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property var history: []
    property int historyIndex: -1

    function goBack() {
        term.backRequested()
    }

    function submit() {
        var command = commandInput.text
        if (command.trim() === "")
            return
        history.push(command)
        if (history.length > 40)
            history.shift()
        historyIndex = history.length
        sys.runCommand(command)
        commandInput.text = ""
    }

    function insertText(text) {
        commandInput.insert(commandInput.cursorPosition, text)
        commandInput.cursorPosition += text.length
        commandInput.forceActiveFocus()
    }

    function recall(offset) {
        if (history.length === 0)
            return
        historyIndex = Math.max(0, Math.min(history.length, historyIndex + offset))
        commandInput.text = historyIndex < history.length ? history[historyIndex] : ""
        commandInput.cursorPosition = commandInput.text.length
        commandInput.forceActiveFocus()
    }

    function special(kind) {
        if (kind === "ctrlc")
            sys.ctrlC()
        else if (kind === "up")
            recall(-1)
        else if (kind === "down")
            recall(1)
        else if (kind === "tab")
            insertText("  ")
        else if (kind === "esc")
            commandInput.text = ""
    }

    ArchyPage {
        anchors.fill: parent
        title: "Terminal"
        largeTitle: ""
        backLabel: "Início"
        rightLabel: "Limpar"
        onBackRequested: term.backRequested()
        onRightClicked: sys.clearTerminal()

        Column {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.bottomMargin: 10
            spacing: 8

            Rectangle {
                id: logBox
                width: parent.width
                height: parent.height - keys.height - bar.height - 16
                radius: theme.radius
                color: "#0B0B0D"
                border.width: 1
                border.color: theme.border
                clip: true

                Flickable {
                    id: logFlick
                    anchors.fill: parent
                    anchors.margins: 10
                    contentWidth: width
                    contentHeight: Math.max(logText.height, height)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Text {
                        id: logText
                        width: logFlick.width
                        text: sys.terminalLog + (sys.terminalBusy ? "\n▌ executando…" : "")
                        color: "#D7F5DC"
                        font.family: "Consolas"
                        font.pixelSize: 9
                        lineHeight: 1.35
                        wrapMode: Text.WrapAnywhere
                        textFormat: Text.PlainText
                    }
                }

                Connections {
                    target: sys
                    function onTerminalChanged() {
                        logFlick.contentY = Math.max(0, logText.height - logFlick.height)
                    }
                }
                Component.onCompleted: logFlick.contentY = Math.max(0, logText.height - logFlick.height)
            }

            Flickable {
                id: keys
                width: parent.width
                height: 26
                contentWidth: keyRow.width
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick

                Row {
                    id: keyRow
                    spacing: 4

                    Repeater {
                        model: [
                            { label: "ESC", kind: "esc" },
                            { label: "TAB", kind: "tab" },
                            { label: "CTRL+C", kind: "ctrlc" },
                            { label: "↑", kind: "up" },
                            { label: "↓", kind: "down" },
                            { label: "/", kind: "/" },
                            { label: "-", kind: "-" },
                            { label: "|", kind: "|" },
                            { label: "~", kind: "~" },
                            { label: "$", kind: "$" },
                            { label: "&", kind: "&" },
                            { label: ">", kind: ">" }
                        ]

                        delegate: KeyCap {
                            keyWidth: 42
                            keyHeight: 26
                            label: modelData.label
                            labelSize: 8
                            baseColor: "#202026"
                            onTapped: {
                                if (modelData.kind.length === 1)
                                    term.insertText(modelData.kind)
                                else
                                    term.special(modelData.kind)
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: bar
                width: parent.width
                height: 40
                radius: theme.radius
                color: "#17171B"

                Text {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "$"
                    color: theme.green
                    font.family: "Consolas"
                    font.pixelSize: 13
                    font.bold: true
                }

                TextInput {
                    id: commandInput
                    objectName: "terminalInput"
                    x: 28
                    width: parent.width - 80
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: theme.text
                    font.family: "Consolas"
                    font.pixelSize: 11
                    selectionColor: theme.blue
                    clip: true
                    property var commit: function () { term.submit() }

                    Text {
                        visible: commandInput.text === "" && !commandInput.activeFocus
                        text: "digite um comando…"
                        color: theme.outline
                        font.pixelSize: 10
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    onActiveFocusChanged: {
                        if (activeFocus)
                            term.inputFocus(commandInput)
                    }
                    onAccepted: term.submit()
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: theme.radius
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    color: sendMouse.pressed ? "#0070DB" : theme.blue

                    Icon {
                        anchors.centerIn: parent
                        name: "play"
                        size: 11
                        color: "#FFFFFF"
                    }
                    MouseArea {
                        id: sendMouse
                        anchors.fill: parent
                        onClicked: term.submit()
                    }
                }
            }
        }
    }
}
