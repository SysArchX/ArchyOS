import QtQuick

// Archy OS home: a silkscreen clock plate, a register of keyed app plates and
// the dock.  Icons sit top-left in their cell with the name under them, which
// reads as a launcher table instead of a centred icon grid.
// Layout state comes from sys.homeColumns and is written back through
// setGrid() / togglePin() / toggleDock() so it survives a reboot.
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
    // Native, Store and Arch .desktop apps in one list, so anything can be pinned.
    readonly property var allMeta: sys.allApps
    readonly property real cellW: width / home.cols
    readonly property real cellH: Math.max(70, (dock.y - pages.y - 18) / home.rows)
    readonly property real iconSize: Math.min(46, home.cellW - 10, home.cellH - 34)

    property bool editing: false
    property string editAppId: ""
    property bool pickerOpen: false
    property string pickerMode: "home"

    function meta(id) {
        var list = home.allMeta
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

    // ------------------------------------------------------------- clock
    Item {
        id: widget
        x: 12
        y: 8
        width: parent.width - 24
        height: 104

        Squircle {
            anchors.fill: parent
            color1: "#15181D"
            color2: "#0F1116"
            outline: theme.border
            outlineWidth: 1
        }

        Rectangle {
            x: 0
            y: 12
            width: 2
            height: 80
            color: theme.primary
            opacity: 0.9
        }

        Text {
            id: widgetKicker
            x: 12
            y: 9
            width: parent.width - 110
            text: "ArchyOS · " + sys.hostname
            color: theme.primary
            font.pixelSize: theme.microSize
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: theme.capsSpacing
            elide: Text.ElideRight
        }

        Text {
            id: widgetTime
            x: 10
            y: 21
            text: sys.clock
            color: theme.text
            font.pixelSize: 40
            font.weight: Font.Light
            font.letterSpacing: -1.4
        }

        Text {
            id: widgetDate
            x: 13
            y: 71
            width: parent.width - 110
            text: sys.dateStr
            color: theme.subtext
            font.pixelSize: 10
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 0.9
            elide: Text.ElideRight
        }

        Text {
            x: 13
            y: 85
            width: parent.width - 110
            text: sys.greeting
            color: theme.outline
            font.pixelSize: 10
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

        Item {
            x: parent.width - 92
            y: 10
            width: 84
            height: 40

            Repeater {
                model: [
                    { glyph: "edit", action: "edit", name: "Editar a tela inicial" },
                    { glyph: "search", action: "search", name: "Buscar no ArchyOS" }
                ]

                delegate: Item {
                    x: index * 44
                    width: 40
                    height: 40

                    Squircle {
                        anchors.fill: parent
                        color1: tilePress.pressed ? theme.press : "transparent"
                        color2: tilePress.pressed ? theme.press : "transparent"
                        outline: theme.hairline
                        outlineWidth: 1
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: modelData.glyph
                        size: 15
                        color: tilePress.pressed ? theme.text : theme.primary
                    }
                    MouseArea {
                        id: tilePress
                        anchors.fill: parent
                        onClicked: {
                            if (modelData.action === "edit")
                                home.editing = !home.editing
                            else
                                home.spotlightRequested()
                        }
                        Accessible.name: modelData.name
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: true
                    }
                }
            }
        }
    }

    // --------------------------------------------------------- register
    Row {
        id: register
        x: 14
        y: widget.y + widget.height + 8
        height: 14
        spacing: 7

        Rectangle {
            width: 2
            height: 9
            color: theme.primary
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: home.editing ? "Editar tela inicial" : "Fixados"
            color: theme.outline
            font.pixelSize: theme.microSize
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: theme.capsSpacing
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: home.apps.length + ""
            color: theme.primary
            font.pixelSize: theme.microSize
            font.bold: true
            font.letterSpacing: 0.6
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // --------------------------------------------------------------- grid
    Flickable {
        id: pages
        x: 0
        y: register.y + register.height + 6
        width: parent.width
        height: parent.height - y - dock.height - 24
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
                                scale: press.pressed ? 0.94 : 1

                                Behavior on scale {
                                    NumberAnimation { duration: sys.ecoMode ? 80 : 130; easing.type: Easing.OutCubic }
                                }

                                AppIcon {
                                    x: 4
                                    y: 2
                                    size: home.iconSize
                                    appId: cell.info.id
                                    glyph: cell.info.icon
                                    tint: cell.info.tint
                                    tint2: Qt.darker(cell.info.tint, 1.6)
                                }

                                Rectangle {
                                    x: 4
                                    y: home.iconSize + 5
                                    width: home.iconSize
                                    height: 1
                                    color: home.editAppId === cell.info.id && home.editing
                                        ? theme.primary : theme.hairline
                                    opacity: 0.8
                                }

                                Text {
                                    x: 4
                                    y: home.iconSize + 9
                                    width: home.cellW - 10
                                    text: cell.info.name
                                    color: home.editAppId === cell.info.id && home.editing
                                        ? theme.primary : theme.text
                                    font.pixelSize: 10
                                    font.bold: home.editAppId === cell.info.id && home.editing
                                    elide: Text.ElideRight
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

    // -------------------------------------------------------- page ticks
    Row {
        id: dots
        visible: home.pages > 1 && !home.editing
        anchors.horizontalCenter: parent.horizontalCenter
        y: pages.y + pages.height + 4
        height: 3
        spacing: 5

        Repeater {
            model: home.pages

            delegate: Rectangle {
                width: Math.round(pages.contentX / pages.width) === index ? 14 : 4
                height: 3
                color: Math.round(pages.contentX / pages.width) === index
                    ? theme.primary
                    : Qt.rgba(theme.text.r, theme.text.g, theme.text.b, 0.30)

                Behavior on width {
                    NumberAnimation { duration: sys.ecoMode ? 80 : 160; easing.type: Easing.OutCubic }
                }
            }
        }
    }

    // --------------------------------------------------------------- dock
    Rectangle {
        id: dock
        x: 12
        width: parent.width - 24
        height: 64
        radius: theme.radius
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        color: theme.dock
        border.width: 1
        border.color: theme.hairline
        visible: !home.editing

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.leftMargin: 12
            width: 28
            height: 1
            color: theme.primary
            opacity: 0.8
        }

        Row {
            anchors.centerIn: parent
            spacing: Math.max(6, Math.min(20, (dock.width - home.dock.length * 48) / Math.max(1, home.dock.length - 1)))

            Repeater {
                model: home.dock

                delegate: Item {
                    property var info: home.meta(modelData)
                    width: 48
                    height: 48
                    scale: dockPress.pressed ? 0.94 : 1

                    Behavior on scale {
                        NumberAnimation { duration: sys.ecoMode ? 80 : 130; easing.type: Easing.OutCubic }
                    }

                    AppIcon {
                        anchors.centerIn: parent
                        size: 44
                        appId: info.id
                        glyph: info.icon
                        tint: info.tint
                        tint2: Qt.darker(info.tint, 1.6)
                    }

                    MouseArea {
                        id: dockPress
                        anchors.fill: parent
                        anchors.margins: -2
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
        height: 58
        radius: theme.radius
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        color: theme.surface
        border.width: 1
        border.color: theme.hairline

        Rectangle {
            x: 0
            y: 10
            width: 2
            height: 38
            color: theme.primary
        }

        Row {
            x: 10
            y: 8
            spacing: 4

            Text {
                text: "Grade"
                color: theme.outline
                font.pixelSize: theme.microSize
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.8
                anchors.verticalCenter: parent.verticalCenter
            }

            Repeater {
                model: [3, 4, 5]

                delegate: Rectangle {
                    width: 30
                    height: 42
                    radius: theme.radius
                    color: home.cols === modelData ? theme.primary : theme.fill

                    Text {
                        anchors.centerIn: parent
                        text: modelData + ""
                        color: home.cols === modelData ? "#08090B" : theme.text
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.leftMargin: -4
                        anchors.rightMargin: -4
                        onClicked: sys.setGrid(modelData)
                        Accessible.name: modelData + " colunas"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: home.editing
                    }
                }
            }
        }

        Rectangle {
            id: editName
            x: 10
            y: 32
            width: 140
            height: 24
            radius: theme.radius
            color: home.editAppId === "" ? theme.primary : theme.fill

            Text {
                x: 8
                width: parent.width - 16
                anchors.verticalCenter: parent.verticalCenter
                text: home.editAppId !== "" ? home.meta(home.editAppId).name : "+ Adicionar app"
                color: home.editAppId === "" ? "#08090B" : theme.text
                font.pixelSize: 10
                font.bold: true
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.6
                elide: Text.ElideRight
            }

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    home.pickerMode = "home"
                    home.pickerOpen = true
                }
                Accessible.name: "Adicionar app à Home ou ao Dock"
                Accessible.role: Accessible.Button
                activeFocusOnTab: home.editing
            }
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 4
            y: 7
            spacing: 2

            Rectangle {
                width: 50
                height: 44
                radius: theme.radius
                color: home.editAppId !== "" && home.isPinned(home.editAppId) ? theme.primary : theme.fill
                Text {
                    anchors.centerIn: parent
                    text: "Fixar"
                    color: home.editAppId !== "" && home.isPinned(home.editAppId) ? "#08090B" : theme.text
                    font.pixelSize: 10
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.leftMargin: -3
                    anchors.rightMargin: -3
                    enabled: home.editAppId !== ""
                    onClicked: sys.togglePin(home.editAppId)
                    Accessible.name: "Fixar na Home"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: home.editing
                }
            }

            Rectangle {
                width: 50
                height: 44
                radius: theme.radius
                color: home.editAppId !== "" && home.isDocked(home.editAppId) ? theme.primary : theme.fill
                Text {
                    anchors.centerIn: parent
                    text: "Dock"
                    color: home.editAppId !== "" && home.isDocked(home.editAppId) ? "#08090B" : theme.text
                    font.pixelSize: 10
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.leftMargin: -3
                    anchors.rightMargin: -3
                    enabled: home.editAppId !== ""
                    onClicked: sys.toggleDock(home.editAppId)
                    Accessible.name: "Adicionar ao Dock"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: home.editing
                }
            }

            Rectangle {
                width: 42
                height: 44
                radius: theme.radius
                color: theme.fill
                border.width: 1
                border.color: theme.hairline
                Text {
                    anchors.centerIn: parent
                    text: "OK"
                    color: theme.primary
                    font.pixelSize: 11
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

    // ------------------------------------------------------- app picker
    ModalSheet {
        id: picker
        anchors.fill: parent
        open: home.pickerOpen
        maxHeight: home.height - 20
        title: "Adicionar app"
        subtitle: home.pickerMode === "dock"
            ? "Dock · " + home.dock.length + " de 5"
            : "Home · " + home.apps.length + " de 12"
        onDismissed: home.pickerOpen = false

        Column {
            anchors.fill: parent
            spacing: 8

            Row {
                width: parent.width
                height: 34
                spacing: 6

                Rectangle {
                    width: (parent.width - 6) / 2
                    height: 34
                    radius: theme.radius
                    color: home.pickerMode === "home" ? theme.primary : theme.fill
                    Text {
                        anchors.centerIn: parent
                        text: "HOME"
                        color: home.pickerMode === "home" ? "#08090B" : theme.text
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 0.9
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: home.pickerMode = "home"
                        Accessible.name: "Fixar na Home"
                        Accessible.role: Accessible.Button
                    }
                }

                Rectangle {
                    width: (parent.width - 6) / 2
                    height: 34
                    radius: theme.radius
                    color: home.pickerMode === "dock" ? theme.primary : theme.fill
                    Text {
                        anchors.centerIn: parent
                        text: "DOCK"
                        color: home.pickerMode === "dock" ? "#08090B" : theme.text
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 0.9
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: home.pickerMode = "dock"
                        Accessible.name: "Colocar no Dock"
                        Accessible.role: Accessible.Button
                    }
                }
            }

            Flickable {
                width: parent.width
                height: parent.height - y
                contentWidth: width
                contentHeight: pickerColumn.height + 4
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: pickerColumn
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: home.allMeta

                        delegate: Rectangle {
                            width: pickerColumn.width
                            height: 44
                            radius: theme.radius
                            color: pickPress.pressed ? theme.high : "transparent"

                            AppIcon {
                                x: 4
                                anchors.verticalCenter: parent.verticalCenter
                                size: 24
                                appId: modelData.id
                                glyph: modelData.icon
                            }

                            Text {
                                x: 38
                                width: parent.width - 100
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.name
                                color: theme.text
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }

                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: home.pickerMode === "home"
                                    ? (home.isPinned(modelData.id) ? "FIXADO" : "+")
                                    : (home.isDocked(modelData.id) ? "NO DOCK" : "+")
                                color: (home.pickerMode === "home"
                                    ? home.isPinned(modelData.id)
                                    : home.isDocked(modelData.id)) ? theme.primary : theme.outline
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 0.6
                            }

                            MouseArea {
                                id: pickPress
                                anchors.fill: parent
                                onClicked: {
                                    if (home.pickerMode === "dock")
                                        sys.toggleDock(modelData.id)
                                    else
                                        sys.togglePin(modelData.id)
                                }
                                Accessible.name: (home.pickerMode === "dock"
                                    ? "Dock: " : "Home: ") + modelData.name
                                Accessible.role: Accessible.Button
                            }
                        }
                    }
                }
            }
        }
    }
}
