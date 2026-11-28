import QtQuick
import "../../ui"

// Single hosted-app template driven by sys.appData()/sys.appAction().
// Placeholders are rendered by store/build_packages.py; no per-app copy needed.
Item {
    id: app
    objectName: "@@ID@@App"

    property string kind: "@@KIND@@"
    property var appInfo: ({})
    property string errorText: ""
    property bool loading: true
    property string pendingActionId: ""
    property string pendingActionLabel: ""

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    function errorOf(value) {
        if (!value || typeof value !== "object")
            return ""
        if (typeof value.error === "string" && value.error !== "")
            return value.error
        if (typeof value.errorMessage === "string" && value.errorMessage !== "")
            return value.errorMessage
        if (value.status === "error" && typeof value.message === "string")
            return value.message
        return ""
    }

    function emptyText() {
        if (app.appInfo && typeof app.appInfo.empty === "string"
                && app.appInfo.empty !== "")
            return app.appInfo.empty
        return "@@DESC@@"
    }

    function glyphOf(value) {
        var name = String(value || "")
        if (name !== "")
            return name
        if (app.kind === "network" || app.kind === "web")
            return "cloud"
        if (app.kind === "media")
            return "play"
        if (app.kind === "data")
            return "server"
        return "grid"
    }

    function sectionTitle(value) {
        var name = String(value || "")
        if (name !== "")
            return name
        return app.kind === "data" ? "Dados" : "Detalhes"
    }

    function hasRows() {
        var sections = (app.appInfo && app.appInfo.sections) ? app.appInfo.sections : []
        for (var i = 0; i < sections.length; i++) {
            var rows = (sections[i] && sections[i].rows) ? sections[i].rows : []
            if (rows.length > 0)
                return true
        }
        return false
    }

    function loadData() {
        if (typeof sys.appData !== "function")
            return {}
        try {
            var value = sys.appData("@@ID@@")
            return (value && typeof value === "object") ? value : {}
        } catch (e) {
            app.errorText = "Falha ao ler os dados: " + String(e)
            return {}
        }
    }

    function reload() {
        app.loading = true
        app.errorText = ""
        app.appInfo = app.loadData()
        if (app.errorText === "")
            app.errorText = app.errorOf(app.appInfo)
        app.loading = !!(app.appInfo && app.appInfo.loading)
    }

    function retry() {
        if (typeof sys.appAction === "function")
            sys.appAction("@@ID@@", "refresh", '{}')
        app.reload()
    }

    function invokeRow(row) {
        if (!row || !row.action || typeof sys.appAction !== "function")
            return
        var ok = sys.appAction("@@ID@@", row.action, JSON.stringify({id:row.id, value:row.value}))
        app.reload()
        if (ok === false)
            app.errorText = "Não foi possível concluir esta ação."
    }

    function invokeAction(action) {
        if (!action || !action.id || typeof sys.appAction !== "function")
            return
        var ok = sys.appAction("@@ID@@", action.id, '{}')
        app.reload()
        if (ok === false)
            app.errorText = "Não foi possível concluir esta ação."
    }

    function runAction(action) {
        if (!action || !action.id)
            return
        if (String(action.style || "") === "destructive") {
            app.pendingActionId = String(action.id)
            app.pendingActionLabel = String(action.label || "Esta ação")
            actionConfirm.titleText = "Confirmar " + app.pendingActionLabel + "?"
            actionConfirm.messageText = "Esta ação pode não ser desfeita."
            actionConfirm.confirmLabel = "Confirmar"
            actionConfirm.confirmName = "CONFIRM"
            actionConfirm.destructive = true
            actionConfirm.open = true
            return
        }
        app.invokeAction(action)
    }

    function clearPending() {
        app.pendingActionId = ""
        app.pendingActionLabel = ""
        actionConfirm.open = false
    }

    function goBack() {
        if (actionConfirm.open) {
            app.clearPending()
            return
        }
        app.backRequested()
    }

    Component.onCompleted: app.reload()

    Connections {
        target: sys
        ignoreUnknownSignals: true
        function onAppDataChanged(id, payload) {
            if (id === undefined || id === "" || id === "@@ID@@")
                app.reload()
        }
    }

    ArchyPage {
        anchors.fill: parent
        title: "@@NAME@@"
        backLabel: "Voltar"
        onBackRequested: app.goBack()

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: contentColumn.height + 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: contentColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                // Header: square tile icon, localized name, category and summary.
                Rectangle {
                    width: parent.width
                    height: Math.max(78, headerText.height + 24)
                    radius: theme.radius
                    color: theme.container
                    border.width: 1
                    border.color: theme.border

                    AppIcon {
                        id: heroIcon
                        x: 12
                        y: 12
                        size: 54
                        appId: "@@ID@@"
                        glyph: app.glyphOf("@@ICON@@")
                        tint: "@@TINT@@"
                        tint2: Qt.darker("@@TINT@@", 1.5)
                    }

                    Column {
                        id: headerText
                        x: 76
                        y: 12
                        width: parent.width - 88
                        spacing: 3

                        Text {
                            width: parent.width
                            text: "@@NAME@@"
                            color: theme.text
                            font.pixelSize: 15
                            font.bold: true
                            elide: Text.ElideRight
                            Accessible.name: text
                            Accessible.role: Accessible.StaticText
                        }
                        Text {
                            width: parent.width
                            text: "@@CATEGORY@@"
                            color: theme.accent
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            Accessible.name: text
                            Accessible.role: Accessible.StaticText
                        }
                        Text {
                            width: parent.width
                            text: app.emptyText()
                            color: theme.subtext
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            Accessible.name: text
                            Accessible.role: Accessible.StaticText
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: app.loading ? 28 : 0
                    color: "transparent"
                    clip: true

                    LoadingSpinner {
                        x: 2
                        anchors.verticalCenter: parent.verticalCenter
                        running: parent.height > 0 && app.loading
                    }
                    Text {
                        x: 30
                        width: parent.width - 30
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Atualizando dados…"
                        color: theme.outline
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Accessible.name: text
                        Accessible.role: Accessible.StaticText
                    }
                }

                Repeater {
                    model: (app.appInfo && app.appInfo.sections) ? app.appInfo.sections : []

                    delegate: Item {
                        property var section: modelData
                        width: contentColumn.width
                        height: sectionColumn.height

                        Column {
                            id: sectionColumn
                            width: parent.width
                            spacing: 0

                            Text {
                                visible: text !== ""
                                x: 2
                                width: parent.width - 4
                                height: visible ? 22 : 0
                                text: app.sectionTitle(section ? section.title : "")
                                color: theme.outline
                                font.pixelSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                                verticalAlignment: Text.AlignBottom
                                Accessible.name: text
                                Accessible.role: Accessible.StaticText
                            }

                            Rectangle {
                                width: parent.width
                                height: rowColumn.height
                                radius: theme.radius
                                color: theme.container
                                clip: true

                                Column {
                                    id: rowColumn
                                    width: parent.width

                                    Repeater {
                                        model: (section && section.rows) ? section.rows : []

                                        delegate: Item {
                                            id: rowItem
                                            property var row: modelData
                                            property string valueText: row && row.value !== undefined
                                                && row.value !== null ? String(row.value) : ""
                                            property real valueWidth: valueText !== ""
                                                ? Math.min(104, valueText.length * 7 + 12) : 0

                                            width: parent.width
                                            height: 44

                                            Rectangle {
                                                anchors.fill: parent
                                                color: rowMouse.pressed ? theme.press
                                                    : "transparent"
                                            }

                                            Rectangle {
                                                x: 10
                                                width: 28
                                                height: 28
                                                radius: theme.radius
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: theme.accent
                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: app.glyphOf(row ? row.icon : "")
                                                    size: 15
                                                    color: "#FFFFFF"
                                                }
                                            }

                                            Text {
                                                x: 48
                                                width: parent.width - 60 - rowItem.valueWidth
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: row && row.label ? String(row.label) : ""
                                                color: theme.text
                                                font.pixelSize: 13
                                                elide: Text.ElideRight
                                                Accessible.name: text
                                                Accessible.role: Accessible.StaticText
                                            }

                                            Text {
                                                anchors.right: parent.right
                                                anchors.rightMargin: 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: rowItem.valueWidth
                                                text: rowItem.valueText
                                                color: theme.outline
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignRight
                                                elide: Text.ElideRight
                                                Accessible.name: text
                                                Accessible.role: Accessible.StaticText
                                            }

                                            Rectangle {
                                                visible: index < ((section && section.rows)
                                                    ? section.rows.length - 1 : -1)
                                                anchors.bottom: parent.bottom
                                                x: 48
                                                width: parent.width - 48
                                                height: 1
                                                color: theme.separator
                                                opacity: 0.5
                                            }

                                            MouseArea {
                                                id: rowMouse
                                                anchors.fill: parent
                                                enabled: !!row && !!row.action
                                                onClicked: app.invokeRow(row)
                                                Accessible.name: row && row.label
                                                    ? String(row.label)
                                                        + (rowItem.valueText !== ""
                                                            ? ", " + rowItem.valueText : "")
                                                    : "Abrir item"
                                                Accessible.role: Accessible.Button
                                                activeFocusOnTab: enabled
                                                Keys.onReturnPressed: app.invokeRow(row)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Empty state uses the backend message when present, otherwise
                // the package description rendered into @@DESC@@.
                Rectangle {
                    visible: !app.loading && app.errorText === "" && !app.hasRows()
                    width: parent.width
                    height: visible ? 128 : 0
                    radius: theme.radius
                    color: theme.container
                    clip: true

                    Column {
                        anchors.centerIn: parent
                        spacing: 8

                        Icon {
                            name: "info"
                            size: 28
                            color: theme.outline
                            anchors.horizontalCenter: parent.horizontalCenter
                            Accessible.name: "Sem itens"
                            Accessible.role: Accessible.Graphic
                        }
                        Text {
                            width: Math.min(232, parent.width)
                            text: app.emptyText()
                            color: theme.subtext
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            Accessible.name: text
                            Accessible.role: Accessible.StaticText
                        }
                        Rectangle {
                            width: 120
                            height: 44
                            radius: theme.radius
                            color: theme.fill

                            Text {
                                anchors.centerIn: parent
                                text: "Atualizar"
                                color: theme.accent
                                font.pixelSize: 13
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: app.retry()
                                Accessible.name: "Atualizar dados"
                                Accessible.role: Accessible.Button
                                activeFocusOnTab: parent.visible
                                Keys.onReturnPressed: app.retry()
                            }
                        }
                    }
                }

                // Inline failure with a 44 px retry bound to the refresh action.
                Rectangle {
                    visible: app.errorText !== ""
                    width: parent.width
                    height: visible ? errorColumn.height + 20 : 0
                    radius: theme.radius
                    color: Qt.rgba(1, 0.27, 0.23, 0.10)
                    border.width: visible ? 1 : 0
                    border.color: Qt.rgba(1, 0.27, 0.23, 0.32)
                    clip: true

                    Column {
                        id: errorColumn
                        x: 10
                        y: 10
                        width: parent.width - 20
                        spacing: 8

                        Text {
                            width: parent.width
                            text: app.errorText
                            color: theme.red
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            Accessible.name: text
                            Accessible.role: Accessible.AlertMessage
                        }
                        Rectangle {
                            width: 120
                            height: 44
                            radius: theme.radius
                            color: theme.fill

                            Text {
                                anchors.centerIn: parent
                                text: "Tentar novamente"
                                color: theme.accent
                                font.pixelSize: 13
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: app.retry()
                                Accessible.name: "Tentar novamente"
                                Accessible.role: Accessible.Button
                                activeFocusOnTab: parent.visible
                                Keys.onReturnPressed: app.retry()
                            }
                        }
                    }
                }

                Repeater {
                    model: (app.appInfo && app.appInfo.actions) ? app.appInfo.actions : []

                    delegate: Rectangle {
                        property var action: modelData
                        property bool destructive: action && String(action.style || "") === "destructive"

                        width: contentColumn.width
                        height: 44
                        radius: theme.radius
                        color: destructive ? Qt.rgba(1, 0.27, 0.23, 0.10) : theme.accent
                        border.width: destructive ? 1 : 0
                        border.color: Qt.rgba(1, 0.27, 0.23, 0.35)

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: actionMouse.pressed ? theme.press : "transparent"
                        }
                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 24
                            text: action && action.label ? String(action.label) : ""
                            color: destructive ? theme.red : "#FFFFFF"
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            Accessible.name: text
                            Accessible.role: Accessible.StaticText
                        }
                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            enabled: !!action && !!action.id
                            onClicked: app.runAction(action)
                            Accessible.name: action && action.label ? String(action.label) : "Ação"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: enabled
                            Keys.onReturnPressed: app.runAction(action)
                        }
                    }
                }
            }
        }
    }

    PowerDialog {
        id: actionConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "CONFIRM" && app.pendingActionId !== "")
                app.invokeAction({ id: app.pendingActionId, style: "destructive" })
            app.clearPending()
        }
        onDismissed: app.clearPending()
    }
}
