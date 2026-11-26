import QtQuick
import "../ui"

// iOS 18 Notes: card grid plus a focused editor with colour accents.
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

    readonly property var palette: ["#FFD60A", "#FF9F0A", "#FF375F", "#BF5AF2", "#0A84FF", "#30D158"]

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

    function openNote(note) {
        notes.editingId = note.id
        notes.draft = note.body
        notes.draftColor = note.color
        notes.editing = true
        Qt.callLater(function () { editor.forceActiveFocus() })
    }

    function newNote() {
        notes.editingId = sys.createNote(notes.draftColor)
        notes.draft = ""
        notes.editing = true
        Qt.callLater(function () { editor.forceActiveFocus() })
    }

    function closeEditor() {
        if (notes.editingId >= 0)
            sys.saveNote(notes.editingId, notes.draft, notes.draftColor)
        notes.editing = false
        notes.editingId = -1
        notes.draft = ""
        notes.dismissKeyboard()
    }

    function discard() {
        if (notes.editingId >= 0)
            sys.deleteNote(notes.editingId)
        notes.editing = false
        notes.editingId = -1
        notes.draft = ""
        notes.dismissKeyboard()
    }

    IOSPage {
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
                            radius: 14
                            color: theme.container
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.05)

                            Rectangle {
                                x: 10
                                y: 10
                                width: 8
                                height: 8
                                radius: 4
                                color: notes.colorOf(modelData.color)
                            }

                            Text {
                                x: 24
                                y: 6
                                width: parent.width - 34
                                text: modelData.title
                                color: theme.text
                                font.pixelSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            Text {
                                x: 10
                                y: 26
                                width: parent.width - 20
                                height: 76
                                text: modelData.body
                                color: theme.subtext
                                font.pixelSize: 9
                                lineHeight: 1.25
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                elide: Text.ElideRight
                                clip: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: notes.openNote(modelData)
                        }
                    }
                }
            }
        }

        Item {
            visible: sys.notes.length === 0
            anchors.fill: parent

            Column {
                anchors.centerIn: parent
                spacing: 6

                Icon {
                    name: "notes"
                    size: 26
                    color: theme.outline
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "Nenhuma nota"
                    color: theme.outline
                    font.pixelSize: 11
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "toque em Nova"
                    color: theme.outline
                    font.pixelSize: 9
                    opacity: 0.7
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
                    x: 2
                    width: 74
                    height: 44

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Icon {
                            name: "chevron-left"
                            size: 13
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
                    }
                }

                Text {
                    anchors.centerIn: parent
                    text: sys.dateStr + " · " + sys.clock
                    color: theme.outline
                    font.pixelSize: 9
                }

                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Icon {
                        name: "trash"
                        size: 15
                        color: theme.red
                        anchors.verticalCenter: parent.verticalCenter

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -10
                            onClicked: notes.discard()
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
                            anchors.margins: -8
                            onClicked: notes.closeEditor()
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
                        radius: 12
                        color: modelData
                        border.width: notes.draftColor === index ? 2 : 0
                        border.color: "#FFFFFF"

                        MouseArea {
                            anchors.fill: parent
                            onClicked: notes.draftColor = index
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: parent.height - 92
                radius: 14
                color: theme.container

                TextEdit {
                    id: editor
                    objectName: "notesEditor"
                    anchors.fill: parent
                    anchors.margins: 12
                    color: theme.text
                    font.pixelSize: 12
                    selectionColor: theme.blue
                    selectedTextColor: "#FFFFFF"
                    wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                    text: notes.draft
                    textFormat: TextEdit.PlainText
                    clip: true

                    onTextChanged: notes.draft = text
                    onActiveFocusChanged: {
                        if (activeFocus)
                            notes.inputFocus(editor)
                    }
                }

                Text {
                    visible: editor.text === ""
                    x: 14
                    y: 14
                    text: "Escreva algo…"
                    color: theme.outline
                    font.pixelSize: 11
                }
            }
        }
    }
}
