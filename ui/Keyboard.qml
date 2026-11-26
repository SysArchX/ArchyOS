import QtQuick

// iOS 18 dark keyboard: prediction strip pinned above the keys, numbers layer
// and a blue return key.
Item {
    id: kb
    height: 186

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
    readonly property int keyH: 27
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
        color: "#1C1C1E"
    }

    Column {
        anchors.fill: parent
        anchors.topMargin: 5
        anchors.leftMargin: kb.pad
        anchors.rightMargin: kb.pad
        spacing: 4

        // Dark prediction bar, iOS style, with hairline separators.
        Rectangle {
            width: parent.width
            height: 24
            radius: 7
            color: "#2C2C2E"

            Row {
                anchors.fill: parent
                anchors.rightMargin: 26
                spacing: 0

                Repeater {
                    model: kb.predictions

                    delegate: Rectangle {
                        width: (kb.width - kb.pad * 2 - 26) / 3
                        height: parent.height
                        color: predMouse.pressed ? "#434345" : "transparent"
                        radius: 6

                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 4
                            text: modelData
                            color: "#FFFFFF"
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                        MouseArea {
                            id: predMouse
                            anchors.fill: parent
                            onClicked: kb.applyPrediction(modelData)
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
                    size: 11
                    color: "#8E8E93"
                    anchors.centerIn: parent
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: kb.hideRequested()
                }
            }
        }

        // Quick punctuation bar, in the iOS key grey.
        Row {
            spacing: 4

            Repeater {
                model: ["/", "-", ".", "_", "@"]

                delegate: KeyCap {
                    keyWidth: (kb.width - kb.pad * 2 - kb.keyGap * 4) / 5
                    keyHeight: 19
                    label: modelData
                    labelSize: 10
                    baseColor: "#2C2C2E"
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
                iconName: "shift"
                baseColor: kb.shift ? "#FFFFFF" : "#2C2C2E"
                textColor: kb.shift ? "#000000" : "#FFFFFF"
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
                    label: kb.shift && kb.mode === 0 ? modelData.toUpperCase() : modelData
                    onTapped: kb.keyPressed(modelData)
                }
            }
            KeyCap {
                keyWidth: kb.keyW * 1.4 + 2
                keyHeight: kb.keyH
                iconName: "backspace"
                baseColor: "#2C2C2E"
                onTapped: kb.backspace()
            }
        }

        Row {
            spacing: kb.keyGap
            KeyCap {
                keyWidth: kb.keyW * 1.5
                keyHeight: kb.keyH
                label: kb.mode === 0 ? "?123" : "ABC"
                labelSize: 9
                baseColor: "#2C2C2E"
                onTapped: kb.mode = kb.mode === 0 ? 1 : 0
            }
            KeyCap {
                keyWidth: kb.keyW * 0.75
                keyHeight: kb.keyH
                label: ","
                onTapped: kb.keyText(",")
            }
            KeyCap {
                keyWidth: kb.keyW * 4.5 + kb.keyGap * 3
                keyHeight: kb.keyH
                label: "espaço"
                labelSize: 9
                onTapped: kb.keyText(" ")
            }
            KeyCap {
                keyWidth: kb.keyW * 0.75
                keyHeight: kb.keyH
                label: "."
                onTapped: kb.keyText(".")
            }
            KeyCap {
                keyWidth: kb.keyW * 1.9 + kb.keyGap
                keyHeight: kb.keyH
                label: "return"
                labelSize: 8
                baseColor: "#0A84FF"
                onTapped: kb.enter()
            }
        }
    }
}
