import QtQuick

// Archy OS App Switcher: overlapping cards in a horizontal carousel.
// Swipe a card up to quit the app, tap it to resume.
Item {
    id: switcher

    property bool open: false
    readonly property int animMs: sys.ecoMode ? 90 : 240

    opacity: switcher.open ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: switcher.animMs; easing.type: Easing.OutCubic } }

    signal closeRequested()
    signal appRequested(string id)
    signal appClosed(string id)

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.72)

        MouseArea {
            anchors.fill: parent
            onClicked: switcher.closeRequested()
        }
    }

    Text {
        x: 22
        y: 16
        text: "Apps em segundo plano"
        color: theme.subtext
        font.pixelSize: 11
        font.bold: true
        opacity: switcher.open ? 1 : 0
    }

    Text {
        anchors.right: parent.right
        anchors.rightMargin: 22
        y: 16
        text: sys.sessions.length > 0 ? "Fechar todos" : ""
        color: theme.blue
        font.pixelSize: 11
        opacity: switcher.open ? 1 : 0

        MouseArea {
            anchors.fill: parent
            anchors.margins: -14
            onClicked: sys.closeAllApps()
            Accessible.name: "Fechar todos os apps"
            Accessible.role: Accessible.Button
            activeFocusOnTab: switcher.open
            Keys.onReturnPressed: sys.closeAllApps()
        }
    }

    Flickable {
        id: carousel
        x: 0
        y: 44
        width: parent.width
        height: 344
        contentWidth: Math.max(width, sys.sessions.length * 200 + 40)
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick

        Row {
            x: sys.sessions.length === 0 ? 0 : 20
            spacing: 14
            height: carousel.height

            Repeater {
                model: sys.sessions

                delegate: Item {
                    id: cardSlot
                    width: 186
                    height: carousel.height
                    property real lift: 0

                    Rectangle {
                        id: card
                        width: parent.width
                        height: 300
                        y: 14 - cardSlot.lift
                        radius: 26
                        clip: true
                        color: "#111114"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.12)
                        scale: cardSlot.lift > 0 ? 0.96 : 1

                        Behavior on y {
                            enabled: !cardDrag.pressed
                            NumberAnimation { duration: switcher.animMs; easing.type: Easing.OutCubic }
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                                GradientStop { position: 1.0; color: modelData.tint }
                            }
                            opacity: 0.35
                        }

                        AppIcon {
                            id: previewIcon
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 22
                            size: 46
                            appId: modelData.id
                            glyph: modelData.icon
                            tint: modelData.tint
                            tint2: Qt.darker(modelData.tint, 1.6)
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 76
                            text: modelData.name
                            color: theme.text
                            font.pixelSize: 12
                            font.bold: true
                            width: parent.width - 20
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                        }

                        Icon {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: 14
                            name: modelData.icon
                            size: 44
                            color: Qt.rgba(1, 1, 1, 0.16)
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 14
                            text: "Em segundo plano · " + modelData.ram + " MB"
                            color: theme.subtext
                            font.pixelSize: 11
                        }

                        // One gesture surface for both tap-to-resume and
                        // swipe-up-to-quit: two overlapping MouseAreas would
                        // let the drag area swallow every tap.
                        MouseArea {
                            id: cardDrag
                            anchors.fill: parent
                            property real startY: 0
                            property bool dragging: false

                            onPressed: (mouse) => {
                                startY = mouse.y
                                dragging = false
                            }
                            onPositionChanged: (mouse) => {
                                var dy = startY - mouse.y
                                if (dy > 6)
                                    dragging = true
                                if (dragging)
                                    cardSlot.lift = Math.max(0, dy)
                            }
                            onReleased: (mouse) => {
                                if (cardSlot.lift > 70)
                                    switcher.appClosed(modelData.id)
                                else if (!dragging)
                                    switcher.appRequested(modelData.id)
                                cardSlot.lift = 0
                            }
                            onCanceled: {
                                cardSlot.lift = 0
                                dragging = false
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 316
                        text: "Deslize para cima para fechar"
                        color: theme.subtext
                        font.pixelSize: 11
                        opacity: cardSlot.lift > 10 ? 1 : 0
                    }
                }
            }
        }
    }

    Column {
        visible: sys.sessions.length === 0
        anchors.centerIn: parent
        spacing: 8

        Icon {
            name: "apps"
            size: 30
            color: theme.outline
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: 0.7
        }
        Text {
            text: "Nenhum app em segundo plano"
            color: theme.outline
            font.pixelSize: 11
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 18
        text: "Toque em um card para retomar"
        color: theme.subtext
        font.pixelSize: 11
    }
}
