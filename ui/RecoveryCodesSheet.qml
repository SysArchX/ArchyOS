import QtQuick

// One-time recovery codes: shows the list returned by the backend, allows
// regenerating them and redeeming a code without leaving Settings.
ModalSheet {
    id: recovery
    title: "Códigos de recuperação"
    subtitle: "Use cada código uma vez se perder o segundo fator."
    maxHeight: 440

    property var codes: []
    property string inputCode: ""
    property string feedback: ""

    signal changed()

    function refresh() {
        if (typeof sys.recoveryCodes === "function")
            recovery.codes = sys.recoveryCodes() || []
        else
            recovery.codes = []
    }

    function asText(value) {
        if (typeof value === "object" && value !== null)
            return String(value.code || value.value || value.id || "")
        return String(value || "")
    }

    function regenerate() {
        if (typeof sys.regenerateRecoveryCodes === "function") {
            sys.regenerateRecoveryCodes()
            recovery.refresh()
            recovery.changed()
            recovery.feedback = "Novos códigos gerados. Guarde-os em local seguro."
        } else {
            recovery.feedback = "Recurso indisponível nesta versão do sistema."
        }
    }

    function redeem() {
        var code = String(recovery.inputCode).trim().toUpperCase()
        if (code === "")
            return
        if (typeof sys.redeemRecoveryCode === "function") {
            var ok = sys.redeemRecoveryCode(code)
            recovery.feedback = ok ? "Código aceito." : "Código inválido ou já usado."
            if (ok) {
                recovery.inputCode = ""
                recovery.refresh()
                recovery.changed()
            }
        } else {
            recovery.feedback = "Recurso indisponível nesta versão do sistema."
        }
    }

    onOpenChanged: if (recovery.open) recovery.refresh()

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: contentColumn
            width: parent.width
            spacing: 8

            Rectangle {
                visible: recovery.codes.length > 0
                width: parent.width
                height: recovery.codes.length * 34 + 16
                radius: theme.radius
                color: theme.container

                Column {
                    x: 12
                    y: 8
                    width: parent.width - 24
                    spacing: 0

                    Repeater {
                        model: recovery.codes

                        delegate: Rectangle {
                            width: parent.width
                            height: 34
                            color: "transparent"

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: recovery.asText(modelData)
                                color: theme.text
                                font.pixelSize: 13
                                font.letterSpacing: 0.8
                            }
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: theme.press
                            }
                        }
                    }
                }
            }

            Item {
                visible: recovery.codes.length === 0
                width: parent.width
                height: 44
                Text {
                    anchors.centerIn: parent
                    text: "Nenhum código disponível"
                    color: theme.outline
                    font.pixelSize: 12
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.fill

                TextInput {
                    id: codeField
                    objectName: "recoveryCodeField"
                    x: 12
                    width: parent.width - 24
                    height: 44
                    text: recovery.inputCode
                    color: theme.text
                    font.pixelSize: 13
                    font.letterSpacing: 0.6
                    maximumLength: 24
                    onTextChanged: recovery.inputCode = text.toUpperCase()
                    onAccepted: recovery.redeem()
                    onActiveFocusChanged: if (activeFocus) recovery.inputFocus(codeField)
                    Accessible.name: "Código de recuperação"
                }
            }

            Row {
                width: parent.width
                spacing: 8

                Rectangle {
                    width: (parent.width - 8) / 2
                    height: 44
                    radius: theme.radius
                    color: theme.blue

                    Text {
                        anchors.centerIn: parent
                        text: "Resgatar"
                        color: "#FFFFFF"
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: recovery.redeem()
                        Accessible.name: "Resgatar código"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: recovery.open
                    }
                }

                Rectangle {
                    width: (parent.width - 8) / 2
                    height: 44
                    radius: theme.radius
                    color: theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: "Gerar novos"
                        color: theme.text
                        font.pixelSize: 12
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: recovery.regenerate()
                        Accessible.name: "Gerar novos códigos"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: recovery.open
                    }
                }
            }

            Text {
                visible: recovery.feedback !== ""
                width: parent.width
                text: recovery.feedback
                color: theme.accent
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
        }
    }
}
