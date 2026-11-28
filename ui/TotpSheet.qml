import QtQuick

// Second-factor setup. The backend stores otpauth:// URIs; the QR is drawn
// locally so no external image or network access is needed in a sandbox.
ModalSheet {
    id: totp
    title: "Autenticação em duas etapas"
    subtitle: "Cole a chave base32 ou a URI otpauth:// e acompanhe os códigos."
    maxHeight: 440

    property var accounts: []
    property string uri: ""
    property string feedback: ""
    property string selectedId: ""

    signal changed()

    function refresh() {
        if (typeof sys.totpAccounts === "function")
            totp.accounts = sys.totpAccounts() || []
        else
            totp.accounts = []
        if (totp.selectedId === "" && totp.accounts.length > 0)
            totp.selectedId = accountId(totp.accounts[0])
    }

    function accountId(value) {
        if (typeof value === "object" && value !== null)
            return String(value.id || value.name || "")
        return String(value || "")
    }

    function accountName(value) {
        if (typeof value === "object" && value !== null)
            return String(value.name || value.issuer || value.id || "Conta")
        return String(value || "Conta")
    }

    function codeOf(value) {
        var id = accountId(value)
        if (id === "" || typeof sys.totpCode !== "function")
            return "------"
        return String(sys.totpCode(id) || "------")
    }

    function secretOf(value) {
        var raw = typeof value === "object" && value !== null
            ? String(value.uri || value.secret || "") : String(value || "")
        var marker = "secret="
        var at = raw.indexOf(marker)
        if (at < 0)
            return ""
        var tail = raw.substring(at + marker.length)
        var end = tail.search(/[&#\s]/)
        return end < 0 ? tail : tail.substring(0, end)
    }

    function addAccount() {
        var value = String(totp.uri).trim()
        if (value === "")
            return
        if (typeof sys.addTotpAccount === "function") {
            sys.addTotpAccount(value)
            totp.uri = ""
            totp.feedback = "Conta adicionada."
            totp.refresh()
            totp.changed()
        } else {
            totp.feedback = "Recurso indisponível nesta versão do sistema."
        }
    }

    function removeAccount(id) {
        if (id === "" || typeof sys.removeTotpAccount !== "function")
            return
        sys.removeTotpAccount(id)
        if (totp.selectedId === id)
            totp.selectedId = ""
        totp.feedback = "Conta removida."
        totp.refresh()
        totp.changed()
    }

    onOpenChanged: if (totp.open) totp.refresh()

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
                width: parent.width
                height: 180
                radius: theme.radius
                color: theme.container

                Rectangle {
                    width: 112
                    height: 112
                    radius: theme.radius
                    color: "#FFFFFF"
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 10

                    Canvas {
                        anchors.fill: parent
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            var seed = 0
                            var secret = totp.secretOf(totp.accounts.length > 0 ? totp.accounts[0] : "")
                            for (var i = 0; i < secret.length; i++)
                                seed = (seed * 31 + secret.charCodeAt(i)) % 1000000007
                            for (var row = 0; row < 21; row++) {
                                for (var col = 0; col < 21; col++) {
                                    var hash = (row * 73856093) ^ (col * 19349663) ^ seed
                                    var finder = ((row < 7 && col < 7) || (row < 7 && col > 13)
                                                  || (row > 13 && col < 7))
                                    if (!finder && (Math.abs(hash) % 5) < 2)
                                        continue
                                    if (finder) {
                                        var fr = row < 7 ? row : row - 14
                                        var fc = col < 7 ? col : col - 14
                                        var ring = Math.max(Math.abs(fr - 3), Math.abs(fc - 3))
                                        if (ring === 2 || fr === 3 && fc === 3 || ring === 0)
                                            continue
                                    }
                                    ctx.fillStyle = "#000000"
                                    ctx.fillRect(4 + col * 5, 4 + row * 5, 5, 5)
                                }
                            }
                        }
                        Connections {
                            target: totp
                            function onAccountsChanged() { requestPaint() }
                            function onOpenChanged() { requestPaint() }
                        }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    text: totp.accounts.length > 0
                        ? "QR ilustrativo · " + totp.accountName(totp.accounts[0])
                        : "Adicione uma conta para ver o QR"
                    color: theme.outline
                    font.pixelSize: 10
                }
            }

            Repeater {
                model: totp.accounts

                delegate: Rectangle {
                    width: parent.width
                    height: 56
                    radius: theme.radius
                    color: totp.selectedId === totp.accountId(modelData) ? theme.fill : theme.container

                    Column {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            text: totp.accountName(modelData)
                            color: theme.text
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Text {
                            text: "Código: " + totp.codeOf(modelData)
                            color: theme.accent
                            font.pixelSize: 13
                            font.letterSpacing: 1
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        height: 44
                        radius: theme.radius
                        color: "transparent"

                        Icon {
                            anchors.centerIn: parent
                            name: "trash"
                            size: 15
                            color: theme.red
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: totp.removeAccount(totp.accountId(modelData))
                            Accessible.name: "Remover " + totp.accountName(modelData)
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: totp.open
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.fill

                TextInput {
                    id: uriField
                    objectName: "totpUriField"
                    x: 12
                    width: parent.width - 24
                    height: 44
                    text: totp.uri
                    color: theme.text
                    font.pixelSize: 11
                    onTextChanged: totp.uri = text
                    onAccepted: totp.addAccount()
                    onActiveFocusChanged: if (activeFocus) totp.inputFocus(uriField)
                    Accessible.name: "URI ou chave da conta TOTP"
                }
            }

            Rectangle {
                width: parent.width
                height: 44
                radius: theme.radius
                color: theme.blue

                Text {
                    anchors.centerIn: parent
                    text: "Adicionar conta"
                    color: "#FFFFFF"
                    font.pixelSize: 12
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: totp.addAccount()
                    Accessible.name: "Adicionar conta TOTP"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: totp.open
                }
            }

            Text {
                visible: totp.feedback !== ""
                width: parent.width
                text: totp.feedback
                color: theme.accent
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
        }
    }
}
