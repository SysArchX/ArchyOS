import QtQuick
import "../ui"

// Archy OS Files: breadcrumb, grouped list, share banner and preview sheet.
Item {
    id: files
    objectName: "filesApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property string dialogMode: ""
    property string targetPath: ""
    property string actionName: ""
    property string actionPath: ""
    property bool actionsOpen: false
    property bool previewOpen: false
    property string previewTitle: ""
    property string previewBody: ""
    property string pendingDeletePath: ""
    property string pendingDeleteName: ""

    function goBack() {
        if (files.previewOpen) {
            files.previewOpen = false
            return
        }
        if (deleteConfirm.open) {
            deleteConfirm.open = false
            return
        }
        if (files.actionsOpen) {
            files.actionsOpen = false
            return
        }
        if (files.dialogMode !== "") {
            files.dialogMode = ""
            files.dismissKeyboard()
            return
        }
        files.backRequested()
    }

    function glyphFor(entry) {
        if (entry.isDir)
            return "files"
        var ext = String(entry.ext || "").toLowerCase()
        if (["png", "jpg", "jpeg", "gif", "webp", "bmp"].indexOf(ext) >= 0)
            return "image"
        if (["txt", "md", "json", "py", "js", "qml", "sh", "conf", "log", "yml", "toml"].indexOf(ext) >= 0)
            return "notes"
        return "files"
    }

    function openEntry(entry) {
        if (entry.isDir) {
            sys.openFolder(entry.path)
        } else {
            var raw = sys.readFile(entry.path) || ""
            // Previews are capped; the full file stays untouched on disk.
            files.previewBody = raw.length > 20000
                ? raw.substring(0, 20000) + "\n\n… visualização truncada em 20.000 caracteres. O arquivo completo permanece no disco."
                : raw
            files.previewTitle = entry.name
            files.previewOpen = true
        }
    }

    function confirmDelete(path, name) {
        files.pendingDeletePath = path
        files.pendingDeleteName = name
        deleteConfirm.titleText = "Excluir item?"
        deleteConfirm.messageText = "“" + name + "” será removido permanentemente."
        deleteConfirm.confirmLabel = "Excluir"
        deleteConfirm.confirmName = "DELETE"
        deleteConfirm.destructive = true
        deleteConfirm.open = true
    }

    function submitName() {
        var value = nameInput.text.trim()
        if (value === "") {
            sys.showToast("Informe um nome")
            return
        }
        if (files.dialogMode === "folder")
            sys.makeDir(value)
        else if (files.dialogMode === "rename")
            sys.renameEntry(files.targetPath, value)
        files.dialogMode = ""
        files.dismissKeyboard()
    }

    ArchyPage {
        anchors.fill: parent
        largeTitle: "Arquivos"
        backLabel: "Início"
        onBackRequested: files.goBack()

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

                // breadcrumb
                Rectangle {
                    width: parent.width
                    height: 38
                    radius: theme.radius
                    color: theme.container

                    Icon {
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        name: "files"
                        size: 14
                        color: theme.blue
                    }

                    Text {
                        x: 30
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 74
                        text: sys.currentPath
                        color: theme.text
                        font.pixelSize: 13
                        elide: Text.ElideMiddle
                    }

                    Item {
                        width: 30
                        height: 30
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Icon {
                            anchors.centerIn: parent
                            name: "chevron-up"
                            size: 13
                            color: theme.blue
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -7
                            onClicked: sys.goUp()
                            Accessible.name: "Pasta superior"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: true
                            Keys.onReturnPressed: sys.goUp()
                        }
                    }
                }

                // share banner
                Rectangle {
                    visible: sys.httpShareOn
                    width: parent.width
                    height: 40
                    radius: theme.radius
                    color: Qt.rgba(0.04, 0.52, 1.0, 0.18)

                    Icon {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: "share"
                        size: 13
                        color: theme.blue
                    }
                    Text {
                        x: 32
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 44
                        text: sys.shareUrl + " · toque para parar"
                        color: theme.blue
                        font.pixelSize: 13
                        elide: Text.ElideRight
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -2
                        anchors.bottomMargin: -2
                        onClicked: sys.stopShare()
                        Accessible.name: "Parar compartilhamento"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: sys.httpShareOn
                    }
                }

                // list
                Rectangle {
                    width: parent.width
                    height: Math.min(230, Math.max(92, Math.floor(fileColumn.height / 46) * 46))
                    radius: theme.radius
                    color: theme.container
                    clip: true

                    Flickable {
                        id: listFlick
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: fileColumn.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: fileColumn
                            width: listFlick.width

                            Repeater {
                                model: sys.files

                                delegate: Item {
                                    id: fileRow
                                    width: fileColumn.width
                                    height: 46

                                    Rectangle {
                                        anchors.fill: parent
                                        color: rowPress.pressed ? theme.press : "transparent"
                                    }

                                    Rectangle {
                                        x: 12
                                        width: 28
                                        height: 28
                                        radius: theme.radius
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: modelData.isDir ? theme.blue : theme.fill

                                        Icon {
                                            anchors.centerIn: parent
                                            name: files.glyphFor(modelData)
                                            size: 14
                                            color: "#FFFFFF"
                                        }
                                    }

                                    Column {
                                        x: 50
                                        width: parent.width - 78
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        Text {
                                            text: modelData.name
                                            color: theme.text
                                            font.pixelSize: 13
                                            elide: Text.ElideMiddle
                                            width: parent.width
                                        }
                                        Text {
                                            text: modelData.isDir ? "Pasta" : modelData.size
                                            color: theme.outline
                                            font.pixelSize: 13
                                        }
                                    }

                                    Icon {
                                        visible: modelData.isDir
                                        anchors.right: parent.right
                                        anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "chevron-right"
                                        size: 11
                                        color: theme.outline
                                    }

                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        x: 50
                                        width: parent.width - 50
                                        height: 1
                                        color: theme.separator
                                        opacity: 0.45
                                    }

                                    MouseArea {
                                        id: rowPress
                                        anchors.fill: parent
                                        onClicked: files.openEntry(modelData)
                                        onPressAndHold: {
                                            files.actionName = modelData.name
                                            files.actionPath = modelData.path
                                            files.actionsOpen = true
                                        }
                                    }
                                }
                            }

                            Item {
                                visible: sys.files.length === 0
                                width: fileColumn.width
                                height: 110

                                Column {
                                    anchors.centerIn: parent
                                    spacing: 5

                                    Icon {
                                        name: "files"
                                        size: 24
                                        color: theme.outline
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        opacity: 0.7
                                    }
                                    Text {
                                        text: "Pasta vazia"
                                        color: theme.outline
                                        font.pixelSize: 13
                                        anchors.horizontalCenter: parent.horizontalCenter
                                    }
                                }
                            }
                        }
                    }
                }

                Row {
                    width: parent.width
                    spacing: 8

                    Rectangle {
                        width: (parent.width - 8) / 2
                        height: 44
                        radius: theme.radius
                        color: theme.container

                        Row {
                            anchors.centerIn: parent
                            spacing: 5

                            Icon {
                                name: "plus"
                                size: 11
                                color: theme.blue
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: "Nova pasta"
                                color: theme.blue
                                font.pixelSize: 13
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                files.targetPath = ""
                                files.dialogMode = "folder"
                                nameInput.text = ""
                                Qt.callLater(function () { nameInput.forceActiveFocus() })
                            }
                        }
                    }

                    Rectangle {
                        width: (parent.width - 8) / 2
                        height: 44
                        radius: theme.radius
                        color: theme.container

                        Row {
                            anchors.centerIn: parent
                            spacing: 5

                            Icon {
                                name: sys.httpShareOn ? "stop" : "share"
                                size: 11
                                color: theme.blue
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: sys.httpShareOn ? "Parar envio" : "Compartilhar"
                                color: theme.blue
                                font.pixelSize: 13
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (sys.httpShareOn)
                                    sys.stopShare()
                                else
                                    sys.shareFolder()
                            }
                        }
                    }
                }

                Text {
                    x: 4
                    text: sys.files.length + " itens · segure para renomear"
                    color: theme.outline
                    font.pixelSize: 13
                }
            }
        }

        // ------------------------------------------------------- preview
        Rectangle {
            visible: files.previewOpen
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.6)

            MouseArea {
                anchors.fill: parent
                onClicked: files.previewOpen = false
                Accessible.name: "Fechar visualização"
                Accessible.role: Accessible.Button
                activeFocusOnTab: files.previewOpen
            }

            Rectangle {
                width: parent.width - 24
                height: parent.height - 24
                y: 12
                x: 12
                radius: theme.radius
                color: "#17171B"
                border.width: 1
                border.color: theme.border

                Text {
                    id: previewHeading
                    x: 16
                    y: 12
                    width: parent.width - 60
                    text: files.previewTitle
                    color: theme.text
                    font.pixelSize: 13
                    font.bold: true
                    elide: Text.ElideMiddle
                }

                Icon {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    y: 14
                    name: "close"
                    size: 13
                    color: theme.outline

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -16
                        onClicked: files.previewOpen = false
                        Accessible.name: "Fechar visualização"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: files.previewOpen
                    }
                }

                Flickable {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: previewHeading.bottom
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 8
                    anchors.bottomMargin: 12
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    clip: true
                    contentWidth: width
                    contentHeight: previewText.height

                    Text {
                        id: previewText
                        width: parent.width
                        text: files.previewBody
                        color: "#E8E8EA"
                        font.family: "Consolas"
                        font.pixelSize: 13
                        lineHeight: 1.35
                        wrapMode: Text.WrapAnywhere
                        textFormat: Text.PlainText
                    }
                }
            }
        }

        // -------------------------------------------------------- actions
        Rectangle {
            visible: files.actionsOpen
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)

            MouseArea {
                anchors.fill: parent
                onClicked: files.actionsOpen = false
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 14
                width: parent.width - 28
                spacing: 8

                Rectangle {
                    width: parent.width
                    height: 64
                    radius: theme.radius
                    color: Qt.rgba(0.17, 0.17, 0.18, 0.98)

                    Column {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 1

                        Text {
                            text: files.actionName
                            color: theme.text
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideMiddle
                            width: parent.width
                        }
                        Text {
                            text: files.actionPath
                            color: theme.outline
                            font.pixelSize: 13
                            elide: Text.ElideMiddle
                            width: parent.width
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: files.actionsOpen = false
                    }
                }

                Rectangle {
                    width: parent.width
                    radius: theme.radius
                    height: actions.height
                    color: Qt.rgba(0.17, 0.17, 0.18, 0.98)

                    Column {
                        id: actions
                        width: parent.width

                        Repeater {
                            model: [
                                { label: "Renomear", danger: false, kind: "rename" },
                                { label: "Compartilhar pasta atual", danger: false, kind: "share" },
                                { label: "Excluir", danger: true, kind: "delete" }
                            ]

                            delegate: Item {
                                width: actions.width
                                height: 46

                                Rectangle {
                                    anchors.top: parent.top
                                    width: parent.width
                                    height: 1
                                    color: theme.separator
                                    opacity: 0.5
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    color: actionPress.pressed ? theme.press : "transparent"
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: modelData.danger ? theme.red : theme.blue
                                    font.pixelSize: 13
                                }

                                MouseArea {
                                    id: actionPress
                                    anchors.fill: parent
                                    onClicked: {
                                        if (modelData.kind === "rename") {
                                            files.targetPath = files.actionPath
                                            files.dialogMode = "rename"
                                            nameInput.text = files.actionName
                                            Qt.callLater(function () { nameInput.forceActiveFocus() })
                                        } else if (modelData.kind === "share") {
                                            sys.shareFolder()
                                        } else {
                                            files.confirmDelete(files.actionPath, files.actionName)
                                        }
                                        files.actionsOpen = false
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 46
                    radius: theme.radius
                    color: Qt.rgba(0.17, 0.17, 0.18, 0.98)

                    Text {
                        anchors.centerIn: parent
                        text: "Cancelar"
                        color: theme.blue
                        font.pixelSize: 13
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: files.actionsOpen = false
                    }
                }
            }
        }

        // --------------------------------------------------- name dialog
        Rectangle {
            visible: files.dialogMode !== ""
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    files.dialogMode = ""
                    files.dismissKeyboard()
                }
            }

            Rectangle {
                width: parent.width - 48
                height: 196
                radius: theme.radius
                anchors.centerIn: parent
                color: Qt.rgba(0.17, 0.17, 0.18, 0.98)
                border.width: 1
                border.color: theme.border

                Column {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 8

                    Text {
                        text: files.dialogMode === "rename" ? "Renomear" : "Nova pasta"
                        color: theme.text
                        font.pixelSize: 14
                        font.bold: true
                    }

                    Rectangle {
                        width: parent.width
                        height: 34
                        radius: theme.radius
                        color: theme.high

                        TextInput {
                            id: nameInput
                            objectName: "filesNameInput"
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            color: theme.text
                            font.pixelSize: 13
                            selectionColor: theme.blue
                            property var commit: function () { files.submitName() }

                            onActiveFocusChanged: {
                                if (activeFocus)
                                    files.inputFocus(nameInput)
                            }
                            onAccepted: files.submitName()
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 8

                        Rectangle {
                            width: (parent.width - 8) / 2
                            height: 44
                            radius: theme.radius
                            color: theme.fill

                            Text {
                                anchors.centerIn: parent
                                text: "Cancelar"
                                color: theme.text
                                font.pixelSize: 13
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    files.dialogMode = ""
                                    files.dismissKeyboard()
                                }
                                Accessible.name: "Cancelar"
                                Accessible.role: Accessible.Button
                                activeFocusOnTab: files.dialogMode !== ""
                            }
                        }

                        Rectangle {
                            width: (parent.width - 8) / 2
                            height: 44
                            radius: theme.radius
                            color: theme.blue

                            Text {
                                anchors.centerIn: parent
                                text: "Salvar"
                                color: "#FFFFFF"
                                font.pixelSize: 13
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: files.submitName()
                                Accessible.name: "Salvar"
                                Accessible.role: Accessible.Button
                                activeFocusOnTab: files.dialogMode !== ""
                                Keys.onReturnPressed: files.submitName()
                            }
                        }
                    }
                }
            }
        }
    }

    PowerDialog {
        id: deleteConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "DELETE" && files.pendingDeletePath !== "")
                sys.deleteEntry(files.pendingDeletePath)
            files.pendingDeletePath = ""
            files.pendingDeleteName = ""
            deleteConfirm.open = false
            files.actionsOpen = false
        }
        onDismissed: {
            files.pendingDeletePath = ""
            files.pendingDeleteName = ""
            deleteConfirm.open = false
        }
    }
}
