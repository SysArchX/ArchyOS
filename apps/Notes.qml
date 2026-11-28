import QtQuick
import "../ui"

// Archy OS Notes: card grid plus a focused editor with colour accents.
// A new note only exists in the backend after it has text and is committed.
Item {
    id: notes
    objectName: "notesApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    property int editingId: -1
    property string draft: ""
    property int draftColor: 0
    property bool editing: false
    property bool draftNew: false
    property string editingTitle: ""
    property int pendingDeleteId: -1

    readonly property var palette: ["#E4B45C", "#C98241", "#D97757", "#8A789C", "#6E9FD1", "#8FBF87"]

    function goBack() {
        if (notes.editing) {
            notes.closeEditor()
            return
        }
        notes.backRequested()
    }

    function colorOf(index) {
        return notes.palette[index % notes.palette.length]
    }

    function finishEditor() {
        notes.editing = false
        notes.editingId = -1
        notes.draftNew = false
        notes.editingTitle = ""
        notes.draft = ""
        notes.dismissKeyboard()
    }

    function saveDraft() {
        if (!notes.editing)
            return
        var value = notes.draft
        if (notes.editingId < 0) {
            if (value.trim() === "") {
                notes.finishEditor()
                return
            }
            notes.editingId = sys.createNote(notes.draftColor)
        }
        sys.saveNote(notes.editingId, value, notes.draftColor)
        notes.finishEditor()
    }

    function closeEditor() {
        notes.saveDraft()
    }

    function openNote(note) {
        notes.editingId = note.id
        notes.draft = note.body
        notes.editingTitle = note.title
        notes.draftColor = note.color
        notes.draftNew = false
        notes.editing = true
        Qt.callLater(function () { editor.forceActiveFocus() })
    }

    function newNote() {
        notes.editingId = -1
        notes.draft = ""
        notes.draftColor = 0
        notes.draftNew = true
        notes.editing = true
        Qt.callLater(function () { editor.forceActiveFocus() })
    }

    function confirmDelete(id, name) {
        notes.pendingDeleteId = id
        deleteConfirm.titleText = "Excluir nota?"
        deleteConfirm.messageText = "“" + name + "” será removida do dispositivo."
        deleteConfirm.confirmLabel = "Excluir"
        deleteConfirm.confirmName = "DELETE"
        deleteConfirm.destructive = true
        deleteConfirm.open = true
    }

    function discard() {
        if (notes.editingId < 0) {
            notes.finishEditor()
            return
        }
        notes.confirmDelete(notes.editingId, notes.editingTitle !== "" ? notes.editingTitle : "esta nota")
    }

    // Autosave when the app is destroyed (switcher close, lock) or the OS
    // moves the window to the background.
    Component.onDestruction: {
        if (notes.editing)
            notes.saveDraft()
    }

    Connections {
        target: Qt.application
        function onStateChanged(state) {
            if (state !== Qt.ApplicationActive && notes.editing)
                notes.saveDraft()
        }
    }

    ArchyPage {
        anchors.fill: parent
        largeTitle: "Notas"
        backLabel: "Início"
        rightLabel: "Nova"
        onBackRequested: notes.goBack()
        onRightClicked: notes.newNote()

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: grid.height + 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Grid {
                id: grid
                x: 16
                y: 4
                width: parent.width - 32
                columns: 2
                spacing: 10

                Repeater {
                    model: sys.notes

                    delegate: Item {
                        width: (grid.width - 10) / 2
                        height: 112

                        Rectangle {
                            anchors.fill: parent
                            radius: theme.radius
                            color: theme.container
                            border.width: 1
                            border.color: theme.border

                            Rectangle {
                                x: 10
                                y: 10
                                width: 8
                                height: 8
                                radius: theme.radius
                                color: notes.colorOf(modelData.color)
                            }

                            Text {
                                x: 24
                                y: 6
                                width: parent.width - 34
                                text: modelData.title
                                color: theme.text
                                font.pixelSize: 13
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            Text {
                                x: 10
                                y: 28
                                width: parent.width - 20
                                height: 74
                                text: modelData.body
                                color: theme.subtext
                                font.pixelSize: 11
                                lineHeight: 1.2
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                elide: Text.ElideRight
                                maximumLineCount: 4
                                clip: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: notes.openNote(modelData)
                            Accessible.name: "Abrir nota " + modelData.title
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: true
                            Keys.onReturnPressed: notes.openNote(modelData)
                        }
                    }
                }
            }
        }

        Item {
            visible: sys.notes.length === 0 && !notes.editing
            anchors.fill: parent

            Column {
                anchors.centerIn: parent
                spacing: 8

                Icon {
                    name: "notes"
                    size: 26
                    color: theme.outline
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "Nenhuma nota"
                    color: theme.text
                    font.pixelSize: 13
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "toque em Nova para escrever"
                    color: theme.subtext
                    font.pixelSize: 11
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }

    // ------------------------------------------------------------- editor
    Rectangle {
        id: editorLayer
        anchors.fill: parent
        visible: notes.editing
        color: "#000000"

        Column {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 4
            anchors.bottomMargin: 8
            spacing: 8

            Item {
                width: parent.width
                height: 44

                Item {
                    x: 0
                    width: 84
                    height: 44

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Icon {
                            name: "chevron-left"
                            size: 14
                            color: theme.blue
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: "Notas"
                            color: theme.blue
                            font.pixelSize: 13
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: notes.closeEditor()
                        Accessible.name: "Salvar e voltar"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: notes.editing
                        Keys.onReturnPressed: notes.closeEditor()
                    }
                }

                Text {
                    anchors.centerIn: parent
                    text: sys.dateStr + " · " + sys.clock
                    color: theme.outline
                    font.pixelSize: 11
                }

                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Icon {
                        name: "trash"
                        size: 16
                        color: theme.red
                        anchors.verticalCenter: parent.verticalCenter

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -14
                            onClicked: notes.discard()
                            Accessible.name: "Excluir nota"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: notes.editing
                        }
                    }

                    Text {
                        text: "OK"
                        color: theme.blue
                        font.pixelSize: 13
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -14
                            onClicked: notes.closeEditor()
                            Accessible.name: "Salvar nota"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: notes.editing
                            Keys.onReturnPressed: notes.closeEditor()
                        }
                    }
                }
            }

            Row {
                width: parent.width
                spacing: 8

                Repeater {
                    model: notes.palette

                    delegate: Rectangle {
                        width: 24
                        height: 24
                        radius: theme.radius
                        color: modelData
                        border.width: notes.draftColor === index ? 2 : 0
                        border.color: "#FFFFFF"

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -10
                            onClicked: notes.draftColor = index
                            Accessible.name: "Cor " + (index + 1)
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: notes.editing
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: parent.height - 92
                radius: theme.radius
                color: theme.container

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 12
                    contentWidth: width
                    contentHeight: Math.max(editor.implicitHeight, height)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.VerticalFlick

                    TextEdit {
                        id: editor
                        objectName: "notesEditor"
                        width: parent.width
                        color: theme.text
                        font.pixelSize: 13
                        selectionColor: theme.blue
                        selectedTextColor: "#FFFFFF"
                        wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                        text: notes.draft
                        textFormat: TextEdit.PlainText

                        onTextChanged: notes.draft = text
                        onActiveFocusChanged: {
                            if (activeFocus)
                                notes.inputFocus(editor)
                        }
                    }
                }

                Text {
                    visible: editor.text === ""
                    x: 14
                    y: 14
                    text: "Escreva algo…"
                    color: theme.outline
                    font.pixelSize: 13
                }
            }
        }
    }

    PowerDialog {
        id: deleteConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "DELETE" && notes.pendingDeleteId >= 0) {
                sys.deleteNote(notes.pendingDeleteId)
                if (notes.editingId === notes.pendingDeleteId)
                    notes.finishEditor()
            }
            notes.pendingDeleteId = -1
            deleteConfirm.open = false
        }
        onDismissed: {
            notes.pendingDeleteId = -1
            deleteConfirm.open = false
        }
    }
}
