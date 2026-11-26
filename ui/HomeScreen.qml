import QtQuick

// iOS 18 home screen: one clock widget, one paged icon grid, frosted dock.
Item {
    id: home

    signal appRequested(string id)

    readonly property int cols: 4
    readonly property int rows: 2
    readonly property int perPage: cols * rows
    readonly property var apps: sys.pinnedApps
    readonly property int pages: Math.max(1, Math.ceil(apps.length / perPage))
    readonly property var dock: sys.dockApps
    readonly property real cellW: width / cols
    readonly property real cellH: Math.max(84, (dock.y - pages.y - 18) / rows)

    function meta(id) {
        var list = sys.appsCatalog
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id)
                return list[i]
        return { "id": id, "name": id, "icon": "grid", "tint": "#0A84FF" }
    }

    // ------------------------------------------------------------- widget
    Rectangle {
        id: widget
        x: 16
        y: 8
        width: parent.width - 32
        height: 100
        radius: 24
        color: Qt.rgba(0.11, 0.11, 0.12, 0.62)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.08)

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
            font.pixelSize: 10
            elide: Text.ElideRight
        }

        MouseArea {
            anchors.fill: parent
            onClicked: home.appRequested("monitor")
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
        interactive: home.pages > 1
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
                                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                                }

                                Item {
                                    width: parent.width
                                    height: 80
                                    y: Math.max(0, (home.cellH - 80) / 2 - 4)

                                    AppIcon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 0
                                        size: 54
                                        appId: cell.info.id
                                        glyph: cell.info.icon
                                        tint: cell.info.tint
                                        tint2: Qt.darker(cell.info.tint, 1.5)
                                    }

                                    Text {
                                        anchors.top: parent.top
                                        anchors.topMargin: 60
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: home.cellW - 4
                                        text: cell.info.name
                                        color: "#FFFFFF"
                                        font.pixelSize: 11
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: press
                                    anchors.fill: parent
                                    onClicked: home.appRequested(cell.info.id)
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
        visible: home.pages > 1
        anchors.horizontalCenter: parent.horizontalCenter
        y: pages.y + pages.height + 4
        spacing: 6

        Repeater {
            model: home.pages

            delegate: Rectangle {
                width: 6
                height: 6
                radius: 3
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
        radius: 22
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        color: theme.dock
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.07)

        Row {
            anchors.centerIn: parent
            spacing: 17

            Repeater {
                model: home.dock

                delegate: Item {
                    property var info: home.meta(modelData)
                    width: 54
                    height: 54
                    scale: dockPress.pressed ? 0.9 : 1

                    Behavior on scale {
                        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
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
                        onClicked: home.appRequested(info.id)
                    }
                }
            }
        }
    }
}
