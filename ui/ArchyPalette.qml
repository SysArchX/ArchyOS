import QtQuick

// Archy OS palette picker: the three directions as one row of plates.
//
// Each plate is tinted with its own accent and carries the direction's caret,
// so the choice is visible before it is applied.  Picking one calls
// sys.choosePalette(), which stores the direction and switches the automatic
// theme off; theme.index then re-tints panels, accent text, the wallpaper and
// the icon artwork (AppIcon follows theme.index).
Item {
    id: picker

    implicitWidth: parent ? parent.width : 288
    implicitHeight: 88

    function choose(value) {
        if (typeof sys.choosePalette === "function")
            sys.choosePalette(value)
        theme.setPalette(value)
    }

    Row {
        x: 12
        y: 12
        width: picker.width - 24
        height: 64
        spacing: 8

        Repeater {
            model: theme.wallpapers

            delegate: Item {
                width: (picker.width - 40) / 3
                height: 64

                Rectangle {
                    anchors.fill: parent
                    radius: theme.radius
                    clip: true
                    color: theme.index === index
                        ? Qt.rgba(modelData.accent.r, modelData.accent.g, modelData.accent.b, 0.16)
                        : theme.container
                    border.width: 1
                    border.color: theme.index === index ? theme.primary : theme.border

                    Rectangle {
                        width: parent.width
                        height: 40
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Qt.rgba(modelData.accent.r, modelData.accent.g,
                                               modelData.accent.b, theme.index === index ? 0.55 : 0.22)
                            }
                            GradientStop {
                                position: 1.0
                                color: Qt.rgba(modelData.accent.r, modelData.accent.g,
                                               modelData.accent.b, 0.04)
                            }
                        }
                    }

                    Rectangle {
                        x: 0
                        y: 0
                        width: 2
                        height: 40
                        color: modelData.accent
                        opacity: theme.index === index ? 1 : 0.6
                    }

                    Text {
                        x: 8
                        y: 45
                        width: parent.width - 16
                        text: modelData.name
                        color: theme.index === index ? theme.text : theme.subtext
                        font.pixelSize: theme.microSize
                        font.bold: true
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: theme.capsSpacing
                        elide: Text.ElideRight
                    }

                    Icon {
                        visible: theme.index === index
                        anchors.right: parent.right
                        anchors.rightMargin: 7
                        y: 6
                        name: "check"
                        size: 11
                        color: theme.text
                    }

                    Rectangle {
                        x: 8
                        y: 58
                        width: parent.width - 16
                        height: 1
                        color: theme.index === index ? theme.primary : theme.hairline
                        opacity: theme.index === index ? 0.9 : 0.6
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: picker.choose(index)
                    Accessible.name: "Paleta " + modelData.name
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                    Keys.onReturnPressed: picker.choose(index)
                }
            }
        }
    }
}
