import QtQuick

// Archy OS home screen: one clock widget, one paged icon grid, frosted dock.
// Grid layout is read from sys.homeColumns and changed through the backend
// setGrid() / togglePin() / toggleDock() methods so it survives a reboot.
Item {
    id: home

    signal appRequested(string id)
    signal spotlightRequested()

    property int cols: (sys.homeColumns >= 3 && sys.homeColumns <= 5) ? sys.homeColumns : 4
    property int rows: home.cols === 3 ? 3 : 2
    readonly property int perPage: home.cols * home.rows
    readonly property var apps: sys.pinnedApps
    readonly property int pages: Math.max(1, Math.ceil(apps.length / perPage))
    readonly property var dock: sys.dockApps
    readonly property real cellW: width / home.cols
    readonly property real cellH: Math.max(70, (dock.y - pages.y - 18) / home.rows)
    readonly property real iconSize: Math.min(54, home.cellW - 8, home.cellH - 20)

    property bool editing: false
    property string editAppId: ""

    function meta(id) {
        var list = sys.appsCatalog
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id)
                return list[i]
        return { "id": id, "name": id, "icon": "grid", "tint": theme.primary }
    }

    function isPinned(id) {
        return sys.pinnedApps.indexOf(id) >= 0
    }

    function isDocked(id) {
        return sys.dockApps.indexOf(id) >= 0
    }

    function selectApp(id) {
        home.editAppId = id
        home.editing = true
    }

    function finishEditing() {
        home.editing = false
        home.editAppId = ""
    }

    // ------------------------------------------------------------- widget
    Rectangle {
        id: widget
        x: 16
        y: 8
        width: parent.width - 32
        height: 100
        radius: theme.radius
        color: Qt.rgba(0.11, 0.11, 0.12, 0.62)
        border.width: 1
        border.color: theme.border

        Text {
            id: widgetTime
            x: 18
            y: 8
            text: sys.clock
            color: theme.text
            font.pixelSize: 42
            font.weight: Font.DemiBold
            font.letterSpacing: -1.6
        }

        Text {
            id: widgetDate
            x: 20
            y: 58
            text: sys.dateStr
            color: theme.text
            font.pixelSize: 12
            font.bold: true
        }

        Text {
            x: 20
            y: 74
            width: parent.width - 40
            text: sys.greeting + " · " + sys.hostname
            color: theme.accent
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        MouseArea {
            anchors.fill: parent
            onClicked: home.appRequested("monitor")
            Accessible.name: "Abrir Monitor"
            Accessible.role: Accessible.Button
            activeFocusOnTab: true
            Keys.onReturnPressed: home.appRequested("monitor")
        }

        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.top: parent.top
            anchors.topMargin: 8
            width: 44
            height: 44
            radius: theme.radius
            color: theme.press
            border.width: 1
            border.color: theme.border

            Icon {
                anchors.centerIn: parent
                name: "search"
                size: 17
                color: theme.accent
            }

            MouseArea {
                anchors.fill: parent
                onClicked: home.spotlightRequested()
                Accessible.name: "Buscar no ArchyOS"
                Accessible.role: Accessible.Button
                activeFocusOnTab: true
                Keys.onReturnPressed: home.spotlightRequested()
            }
        }

        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 58
            anchors.top: parent.top
            anchors.topMargin: 8
            width: 44
            height: 44
            radius: theme.radius
            color: theme.press
            border.width: 1
            border.color: theme.border

            Icon {
                anchors.centerIn: parent
                name: "edit"
                size: 16
                color: theme.accent
            }

            MouseArea {
                anchors.fill: parent
                onClicked: home.editing = !home.editing
                Accessible.name: home.editing ? "Sair da edição da tela inicial" : "Editar tela inicial"
                Accessible.role: Accessible.Button
                activeFocusOnTab: true
            }
        }
    }

    // --------------------------------------------------------------- grid
    Flickable {
        id: pages
        x: 0
        y: widget.y + widget.height + 14
        width: parent.width
        height: parent.height - y - dock.height - 26
        contentWidth: home.pages * width
        contentHeight: height
        clip: true
        interactive: home.pages > 1 && !home.editing
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick

        Row {
            width: pages.contentWidth
            height: pages.height

            Repeater {
                model: home.pages

                delegate: Item {
                    width: pages.width
                    height: pages.height

                    Repeater {
                        model: home.apps.slice(index * home.perPage, index * home.perPage + home.perPage)

                        delegate: Item {
                            id: cell
                            property var info: home.meta(modelData)
                            x: (index % home.cols) * home.cellW
                            y: Math.floor(index / home.cols) * home.cellH
                            width: home.cellW
                            height: home.cellH

                            Item {
                                width: parent.width
                                height: home.cellH
                                scale: press.pressed ? 0.9 : 1

                                Behavior on scale {
                                    NumberAnimation { duration: sys.ecoMode ? 80 : 120; easing.type: Easing.OutCubic }
                                }

                                Item {
                                    width: parent.width
                                    height: home.cellH - 4
                                    y: 0

                                    AppIcon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 0
                                        size: home.iconSize
                                        appId: cell.info.id
                                        glyph: cell.info.icon
                                        tint: cell.info.tint
                                        tint2: Qt.darker(cell.info.tint, 1.5)
                                    }

                                    Text {
                                        anchors.top: parent.top
                                        anchors.topMargin: home.iconSize + 3
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: home.cellW - 4
                                        text: cell.info.name
                                        color: home.editAppId === cell.info.id && home.editing ? theme.accent : "#FFFFFF"
                                        font.pixelSize: 11
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: press
                                    anchors.fill: parent
                                    onClicked: {
                                        if (home.editing)
                                            home.selectApp(cell.info.id)
                                        else
                                            home.appRequested(cell.info.id)
                                    }
                                    Accessible.name: cell.info.name
                                    Accessible.role: Accessible.Button
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: home.appRequested(cell.info.id)
                                }
                            }
                        }
                    }
                }
            }
        }

        onMovementEnded: {
            var page = Math.round(contentX / width)
            contentX = Math.max(0, Math.min(home.pages - 1, page)) * width
        }
    }

    // -------------------------------------------------------- page dots
    Row {
        id: dots
        visible: home.pages > 1 && !home.editing
        anchors.horizontalCenter: parent.horizontalCenter
        y: pages.y + pages.height + 4
        spacing: 6

        Repeater {
            model: home.pages

            delegate: Rectangle {
                width: 6
                height: 6
                radius: theme.radius
                color: Math.round(pages.contentX / pages.width) === index
                    ? "#FFFFFF"
                    : Qt.rgba(1, 1, 1, 0.35)
            }
        }
    }

    // --------------------------------------------------------------- dock
    Rectangle {
        id: dock
        x: 12
        width: parent.width - 24
        height: 66
        radius: theme.radius
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        color: theme.dock
        border.width: 1
        border.color: theme.border
        visible: !home.editing

        Row {
            anchors.centerIn: parent
            spacing: Math.max(2, Math.min(17, (dock.width - home.dock.length * 54) / Math.max(1, home.dock.length - 1)))

            Repeater {
                model: home.dock

                delegate: Item {
                    property var info: home.meta(modelData)
                    width: 54
                    height: 54
                    scale: dockPress.pressed ? 0.9 : 1

                    Behavior on scale {
                        NumberAnimation { duration: sys.ecoMode ? 80 : 120; easing.type: Easing.OutCubic }
                    }

                    AppIcon {
                        anchors.fill: parent
                        size: 54
                        appId: info.id
                        glyph: info.icon
                        tint: info.tint
                        tint2: Qt.darker(info.tint, 1.5)
                    }

                    MouseArea {
                        id: dockPress
                        anchors.fill: parent
                        anchors.margins: -5
                        onClicked: home.appRequested(info.id)
                        Accessible.name: info.name
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: true
                    }
                }
            }
        }
    }

    // --------------------------------------------------- home editor bar
    Rectangle {
        visible: home.editing
        x: 8
        width: home.width - 16
        height: 60
        radius: theme.radius
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        color: Qt.rgba(0.17, 0.17, 0.18, 0.98)
        border.width: 1
        border.color: theme.border

        Row {
            x: 8
            y: 8
            spacing: 4

            Text {
                text: "Grade"
                color: theme.outline
                font.pixelSize: 11
                anchors.verticalCenter: parent.verticalCenter
            }

            Repeater {
                model: [3, 4, 5]

                delegate: Rectangle {
                    width: 32
                    height: 44
                    radius: theme.radius
                    color: home.cols === modelData ? theme.accent : theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: modelData + ""
                        color: home.cols === modelData ? "#FFFFFF" : theme.text
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.leftMargin: -5
                        anchors.rightMargin: -5
                        onClicked: sys.setGrid(modelData)
                        Accessible.name: modelData + " colunas"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: home.editing
                    }
                }
            }
        }

        Text {
            id: editName
            x: 8
            y: 42
            width: home.width - 150
            text: home.editAppId !== "" ? home.meta(home.editAppId).name : "Selecione um app"
            color: theme.text
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 4
            y: 8
            spacing: 2

            Rectangle {
                width: 52
                height: 44
                radius: theme.radius
                color: home.editAppId !== "" && home.isPinned(home.editAppId) ? theme.blue : theme.fill
                Text {
                    anchors.centerIn: parent
                    text: "Fixar"
                    color: "#FFFFFF"
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.leftMargin: -4
                    anchors.rightMargin: -4
                    enabled: home.editAppId !== ""
                    onClicked: sys.togglePin(home.editAppId)
                    Accessible.name: "Fixar na Home"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: home.editing
                }
            }

            Rectangle {
                width: 52
                height: 44
                radius: theme.radius
                color: home.editAppId !== "" && home.isDocked(home.editAppId) ? theme.blue : theme.fill
                Text {
                    anchors.centerIn: parent
                    text: "Dock"
                    color: "#FFFFFF"
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.leftMargin: -4
                    anchors.rightMargin: -4
                    enabled: home.editAppId !== ""
                    onClicked: sys.toggleDock(home.editAppId)
                    Accessible.name: "Adicionar ao Dock"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: home.editing
                }
            }

            Rectangle {
                width: 44
                height: 44
                radius: theme.radius
                color: theme.green
                Text {
                    anchors.centerIn: parent
                    text: "OK"
                    color: "#FFFFFF"
                    font.pixelSize: 12
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: home.finishEditing()
                    Accessible.name: "Concluir edição"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: home.editing
                }
            }
        }
    }
}
