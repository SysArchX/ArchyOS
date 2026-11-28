import QtQuick

// Archy OS keyboard: prediction strip pinned above the keys, numbers layer
// and an accent return key.  Keys keep the compact look but expose 44 px
// touch surfaces through KeyCap.touchMargin.
Item {
    id: kb
    height: 200

    property var target: null
    property string appId: ""
    property int mode: 0 // 0 letters, 1 numbers, 2 symbols
    property bool shift: false
    property var predictions: []

    signal keyText(string text)
    signal backspace()
    signal enter()
    signal hideRequested()

    readonly property int pad: 4
    readonly property int keyGap: 3
    readonly property int keyH: 32
    readonly property int touchMargin: 6
    readonly property real keyW: (width - pad * 2 - keyGap * 9) / 10

    function refreshPredictions() {
        var text = target && target.text !== undefined ? target.text : ""
        predictions = sys.suggestions(appId, text)
    }

    function keyPressed(text) {
        var value = shift && mode === 0 ? text.toUpperCase() : text
        if (shift && mode === 0)
            shift = false
        kb.keyText(value)
    }

    function applyPrediction(word) {
        if (!target)
            return
        var text = target.text || ""
        var pos = target.cursorPosition
        var head = text.substring(0, pos)
        var start = head.lastIndexOf(" ") + 1
        target.remove(start, pos)
        target.insert(start, word + " ")
        target.cursorPosition = start + word.length + 1
    }

    onTargetChanged: refreshPredictions()
    onAppIdChanged: refreshPredictions()

    Connections {
        target: kb.target
        function onTextChanged() { kb.refreshPredictions() }
        function onCursorPositionChanged() { kb.refreshPredictions() }
    }

    Rectangle {
        anchors.fill: parent
        color: theme.container
    }

    Column {
        anchors.fill: parent
        anchors.topMargin: 5
        anchors.leftMargin: kb.pad
        anchors.rightMargin: kb.pad
        spacing: 4

        // Prediction bar with the same graphite surface and hairline separators.
        Rectangle {
            width: parent.width
            height: 24
            radius: theme.radius
            color: theme.high

            Row {
                anchors.fill: parent
                anchors.rightMargin: 26
                spacing: 0

                Repeater {
                    model: kb.predictions

                    delegate: Rectangle {
                        width: (kb.width - kb.pad * 2 - 26) / 3
                        height: parent.height
                        color: predMouse.pressed ? theme.fill : "transparent"
                        radius: theme.radius
                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 4
                            text: modelData
                            color: theme.text
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                        MouseArea {
                            id: predMouse
                            anchors.fill: parent
                            anchors.topMargin: -10
                            anchors.bottomMargin: -10
                            onClicked: kb.applyPrediction(modelData)
                            Accessible.name: "Sugestão " + modelData
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: true
                        }
                    }
                }
            }

            Item {
                width: 24
                height: parent.height
                anchors.right: parent.right

                Icon {
                    name: "chevron-down"
                    size: 12
                    color: theme.outline
                    anchors.centerIn: parent
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.leftMargin: -10
                    anchors.topMargin: -10
                    anchors.bottomMargin: -10
                    anchors.rightMargin: -10
                    onClicked: kb.hideRequested()
                    Accessible.name: "Ocultar teclado"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                }
            }
        }

        // Quick punctuation bar, in the Archy OS key grey.
        Row {
            spacing: 4

            Repeater {
                model: ["/", "-", ".", "_", "@"]

                delegate: KeyCap {
                    keyWidth: (kb.width - kb.pad * 2 - kb.keyGap * 4) / 5
                    keyHeight: 19
                    touchMargin: 12
                    label: modelData
                    labelSize: 11
                    baseColor: "#202026"
                    onTapped: kb.keyText(modelData)
                }
            }
        }

        Row {
            spacing: kb.keyGap
            Repeater {
                model: kb.mode === 0
                    ? ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
                    : kb.mode === 1
                        ? ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
                        : ["[", "]", "{", "}", "<", ">", "~", "^", "`", "\\"]
                delegate: KeyCap {
                    keyWidth: kb.keyW
                    keyHeight: kb.keyH
                    touchMargin: kb.touchMargin
                    label: kb.shift && kb.mode === 0 ? modelData.toUpperCase() : modelData
                    onTapped: kb.keyPressed(modelData)
                }
            }
        }

        Row {
            spacing: kb.keyGap
            Repeater {
                model: kb.mode === 0
                    ? ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
                    : kb.mode === 1
                        ? ["@", "#", "$", "%", "&", "*", "(", ")", "'"]
                        : ["€", "£", "¥", "•", "°", "©", "®", "™", "§"]
                delegate: KeyCap {
                    keyWidth: kb.keyW
                    keyHeight: kb.keyH
                    touchMargin: kb.touchMargin
                    label: kb.shift && kb.mode === 0 ? modelData.toUpperCase() : modelData
                    onTapped: kb.keyPressed(modelData)
                }
            }
        }

        Row {
            spacing: kb.keyGap
            KeyCap {
                keyWidth: kb.keyW * 1.4 + 2
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                iconName: "shift"
                baseColor: kb.shift ? theme.primary : theme.high
                textColor: kb.shift ? theme.onPrimary : theme.text
                onTapped: kb.shift = !kb.shift
            }
            Repeater {
                model: kb.mode === 0
                    ? ["z", "x", "c", "v", "b", "n", "m"]
                    : kb.mode === 1
                        ? ["-", "_", "+", "=", "/", ":", ";"]
                        : ["«", "»", "“", "”", "…", "·", "—"]
                delegate: KeyCap {
                    keyWidth: kb.keyW
                    keyHeight: kb.keyH
                    touchMargin: kb.touchMargin
                    label: kb.shift && kb.mode === 0 ? modelData.toUpperCase() : modelData
                    onTapped: kb.keyPressed(modelData)
                }
            }
            KeyCap {
                keyWidth: kb.keyW * 1.4 + 2
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                iconName: "backspace"
                baseColor: "#202026"
                onTapped: kb.backspace()
            }
        }

        Row {
            spacing: kb.keyGap
            KeyCap {
                keyWidth: kb.keyW * 1.5
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                label: kb.mode === 0 ? "?123" : "ABC"
                labelSize: 10
                baseColor: "#202026"
                onTapped: kb.mode = kb.mode === 0 ? 1 : 0
            }
            KeyCap {
                keyWidth: kb.keyW * 0.75
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                label: ","
                onTapped: kb.keyText(",")
            }
            KeyCap {
                keyWidth: kb.keyW * 4.5 + kb.keyGap * 3
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                label: "espaço"
                labelSize: 10
                onTapped: kb.keyText(" ")
            }
            KeyCap {
                keyWidth: kb.keyW * 0.75
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                label: "."
                onTapped: kb.keyText(".")
            }
            KeyCap {
                keyWidth: kb.keyW * 1.9 + kb.keyGap
                keyHeight: kb.keyH
                touchMargin: kb.touchMargin
                label: "return"
                labelSize: 10
                baseColor: theme.primary
                onTapped: kb.enter()
            }
        }
    }
}
