import QtQuick
import "../ui"

// ArchyOS Store - Archy OS App Store style catalog hosted on the Oracle VPS.
Item {
    id: store
    objectName: "storeApp"

    signal backRequested()
    signal appRequested(string id)
    signal inputFocus(var field)
    signal dismissKeyboard()

    property string category: "Todos"
    property string query: ""
    property var selected: null
    property bool detail: false
    property bool refreshing: false
    property string pendingUninstallId: ""
    property string pendingInstallId: ""
    property string pendingName: ""
    property var pendingPackages: []
    property var pendingDependencies: []
    property var selectedManifest: store.manifestOf(store.selected ? store.selected.id : "")

    readonly property var categories: ["Todos", "Produtividade", "Financeiro", "Notícias", "Rede", "Mídia", "Educação", "Utilidades"]
    readonly property var filteredApps: store.computeApps(sys.storeApps, store.category, store.query)

    // Arguments make the filter binding explicit for the QML engine.
    function computeApps(list, cat, needleRaw) {
        var out = []
        var source = list || []
        var needle = String(needleRaw || "").toLowerCase()
        for (var i = 0; i < source.length; i++) {
            var item = source[i]
            var inCategory = cat === "Todos" || item.category === cat
            var inSearch = needle === "" ||
                String(item.name || "").toLowerCase().indexOf(needle) >= 0 ||
                String(item.description || "").toLowerCase().indexOf(needle) >= 0
            if (inCategory && inSearch)
                out.push(item)
        }
        return out
    }

    function back() {
        store.dismissKeyboard()
        if (uninstallConfirm.open) {
            uninstallConfirm.open = false
            return
        }
        if (dependencySheet.open) {
            dependencySheet.close()
            return
        }
        if (permissionsSheet.open) {
            permissionsSheet.close()
            return
        }
        if (store.detail) {
            store.detail = false
            store.selected = null
            return
        }
        store.backRequested()
    }

    function openSelected(id) {
        if (sys.appMeta(id) !== "{}")
            store.appRequested(id)
        else
            sys.showToast("Instale o app primeiro")
    }

    function refresh() {
        store.refreshing = true
        sys.storeRefresh()
    }

    function clearFilter() {
        store.category = "Todos"
        store.query = ""
        search.text = ""
        store.dismissKeyboard()
    }

    // The installer runs pacman for the packages an app declares, so the user
    // has to accept those before the download starts.  Permissions do not block:
    // they are shown in the permissions sheet and enforced at runtime.
    function requestInstall(item) {
        if (!item || sys.storeBusy) {
            return
        }
        var prompt = (typeof sys.dependencyPrompt === "function")
            ? (sys.dependencyPrompt(item.id) || {}) : {}
        var packages = store.valuesOf(prompt.pacman)
        var dependencies = store.valuesOf(prompt.dependencies)
        if (prompt.required && !prompt.consented && (packages.length > 0 || dependencies.length > 0)) {
            store.pendingInstallId = item.id
            store.pendingName = item.name
            store.pendingPackages = packages
            store.pendingDependencies = dependencies
            dependencySheet.open = true
            return
        }
        sys.storeInstall(item.id)
    }

    function acceptDependencies() {
        var id = store.pendingInstallId
        store.pendingInstallId = ""
        dependencySheet.open = false
        if (id === "")
            return
        sys.confirmDependencies(id, true)
        sys.storeInstall(id)
    }

    function confirmUninstall(id, name) {
        store.pendingUninstallId = id
        uninstallConfirm.titleText = "Desinstalar " + name + "?"
        uninstallConfirm.messageText = "O app e seus dados locais serão removidos do ArchyOS."
        uninstallConfirm.confirmLabel = "Desinstalar"
        uninstallConfirm.confirmName = "UNINSTALL"
        uninstallConfirm.destructive = true
        uninstallConfirm.open = true
    }

    function glyphOf(item) {
        return item && item.icon ? item.icon : "grid"
    }

    // The manifest is optional while the backend contract is landing.  These
    // helpers keep the detail page readable whether it is a dict or absent.
    function manifestOf(id) {
        if (!id || typeof sys.appManifest !== "function")
            return {}
        var value = sys.appManifest(id)
        return (value && typeof value === "object") ? value : {}
    }

    function valuesOf(value) {
        if (typeof value === "string" && value !== "")
            return value.split(/[ ,;]+/)
        if (!value || typeof value.length !== "number")
            return []
        var out = []
        for (var i = 0; i < value.length; i++) {
            if (value[i] !== undefined && value[i] !== null && String(value[i]) !== "")
                out.push(String(value[i]))
        }
        return out
    }

    function permissionList(m) {
        return store.valuesOf(m && m.permissions)
    }

    function dependencyList(m) {
        return store.valuesOf(m && m.dependencies)
    }

    function changelogOf(m) {
        if (!m)
            return ""
        if (typeof m.changelog === "string")
            return m.changelog
        return store.valuesOf(m.changelog).join("\n")
    }

    function permissionLabel(value) {
        if (typeof value === "object" && value !== null)
            return String(value.name || value.id || value.capability || "")
        return String(value || "")
    }

    function hasPermission(capability) {
        return typeof sys.appPermission === "function"
            && store.selected
            && !!sys.appPermission(store.selected.id, capability)
    }

    function missingPermission() {
        var list = store.permissionList(store.selectedManifest)
        for (var i = 0; i < list.length; i++)
            if (!store.hasPermission(store.permissionLabel(list[i])))
                return true
        return false
    }

    Component.onCompleted: store.refresh()

    Connections {
        target: sys
        function onStoreChanged() {
            if (!sys.storeBusy)
                store.refreshing = false
        }
    }

    ArchyPage {
        anchors.fill: parent
        title: "ArchyOS Store"
        largeTitle: store.detail ? "" : "Store"
        backLabel: "Início"
        onBackRequested: store.back()

        // ------------------------------------------------------------ list
        Column {
            anchors.fill: parent
            visible: !store.detail
            spacing: 6

            Rectangle {
                x: 16
                width: parent.width - 32
                height: 44
                radius: theme.radius
                color: theme.container
                border.width: 1
                border.color: theme.border

                Icon {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 16
                    color: theme.outline
                }
                TextInput {
                    id: search
                    x: 36
                    y: 6
                    width: parent.width - 48
                    height: 32
                    color: theme.text
                    font.pixelSize: 13
                    onTextChanged: store.query = text
                    onFocusChanged: {
                        if (focus) store.inputFocus(search)
                        else store.dismissKeyboard()
                    }
                    Accessible.name: "Buscar apps"
                }
                Text {
                    x: 36
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Buscar apps"
                    color: theme.outline
                    opacity: 0.7
                    font.pixelSize: 13
                    visible: search.text === ""
                }
            }

            Flickable {
                x: 8
                width: parent.width - 16
                height: 44
                contentWidth: tabs.width
                contentHeight: 44
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: tabs
                    height: 44
                    spacing: 5
                    Repeater {
                        model: store.categories
                        delegate: Rectangle {
                            width: Math.max(56, label.implicitWidth + 20)
                            height: 36
                            radius: theme.radius
                            color: store.category === modelData ? theme.accent : theme.container
                            border.width: store.category === modelData ? 0 : 1
                            border.color: theme.border
                            Text {
                                id: label
                                anchors.centerIn: parent
                                text: modelData
                                color: store.category === modelData ? "white" : theme.subtext
                                font.pixelSize: 11
                                font.bold: store.category === modelData
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.topMargin: -4
                                anchors.bottomMargin: -4
                                onClicked: store.category = modelData
                                Accessible.name: "Categoria " + modelData
                                Accessible.role: Accessible.Button
                                Accessible.checked: store.category === modelData
                                activeFocusOnTab: true
                                Keys.onReturnPressed: store.category = modelData
                            }
                        }
                    }
                }
            }

            Rectangle {
                x: 16
                width: parent.width - 32
                height: 44
                radius: theme.radius
                color: "transparent"

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    LoadingSpinner { running: store.refreshing || sys.storeBusy; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: sys.storeOnline
                            ? "VPS conectada · " + sys.storeMessage
                            : "Modo offline · " + sys.storeMessage
                        color: sys.storeOnline ? theme.green : theme.orange
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        width: store.width - 132
                    }
                }

                Rectangle {
                    visible: sys.storeUpdateAvailable
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 96
                    height: 26
                    radius: theme.radius
                    color: theme.blue
                    Text {
                        anchors.centerIn: parent
                        text: "Atualização"
                        color: "#FFFFFF"
                        font.pixelSize: 11
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: store.refresh()
                    Accessible.name: "Atualizar catálogo"
                    Accessible.role: Accessible.Button
                    activeFocusOnTab: true
                    Keys.onReturnPressed: store.refresh()
                }
            }

            // Inline error with retry instead of a silent offline list.
            Rectangle {
                visible: !sys.storeOnline && sys.storeMessage !== "" && !sys.storeBusy
                x: 16
                width: parent.width - 32
                height: visible ? 64 : 0
                radius: theme.radius
                color: Qt.rgba(1, 0.27, 0.23, 0.12)
                border.width: 1
                border.color: Qt.rgba(1, 0.27, 0.23, 0.35)

                Text {
                    x: 10
                    y: 6
                    width: parent.width - 20
                    text: "Não foi possível carregar: " + sys.storeMessage
                    color: theme.red
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Text {
                    x: 10
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    text: "Tentar novamente"
                    color: theme.blue
                    font.pixelSize: 13
                    font.bold: true

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -8
                        onClicked: store.refresh()
                        Accessible.name: "Tentar novamente"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: true
                    }
                }
            }

            ListView {
                id: list
                x: 0
                width: parent.width
                height: parent.height - y
                model: store.filteredApps
                clip: true
                cacheBuffer: 96
                boundsBehavior: Flickable.StopAtBounds
                delegate: Rectangle {
                    x: 16
                    width: list.width - 32
                    height: 72
                    radius: theme.radius
                    color: theme.container
                    border.width: 1
                    border.color: theme.border

                    AppIcon {
                        x: 9
                        y: 10
                        size: 52
                        appId: modelData.id
                        glyph: store.glyphOf(modelData)
                        tint: modelData.tint || theme.accent
                        tint2: Qt.darker(modelData.tint || theme.accent, 1.5)
                    }

                    Column {
                        x: 68
                        y: 9
                        width: parent.width - 136
                        spacing: 2
                        Text {
                            width: parent.width
                            text: modelData.name || ""
                            color: theme.text
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: modelData.category || ""
                            color: theme.accent
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: modelData.description || ""
                            color: theme.subtext
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 60
                        height: 44
                        radius: theme.radius
                        color: modelData.installed ? theme.fill : theme.accent
                        border.width: modelData.installed ? 1 : 0
                        border.color: theme.border
                        Text {
                            anchors.centerIn: parent
                            text: sys.storeBusy ? "…" : (modelData.installed ? "Abrir" : "Obter")
                            color: modelData.installed ? theme.text : "white"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (sys.storeBusy) return
                                if (modelData.installed)
                                    store.openSelected(modelData.id)
                                else {
                                    store.selected = modelData
                                    store.detail = true
                                }
                            }
                            Accessible.name: modelData.installed ? "Abrir " + modelData.name : "Obter " + modelData.name
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: true
                            Keys.onReturnPressed: {
                                if (sys.storeBusy) return
                                store.selected = modelData
                                store.detail = true
                            }
                        }
                    }

                    MouseArea {
                        x: 0
                        y: 0
                        width: parent.width - 76
                        height: parent.height
                        onClicked: {
                            store.selected = modelData
                            store.detail = true
                        }
                        Accessible.name: "Detalhes de " + modelData.name
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: true
                        Keys.onReturnPressed: {
                            store.selected = modelData
                            store.detail = true
                        }
                    }
                }
            }

            // Centred empty state with a one-tap filter reset.
            Item {
                x: 0
                y: list.y
                width: parent.width
                height: list.height
                visible: store.filteredApps.length === 0 && !sys.storeBusy

                Column {
                    anchors.centerIn: parent
                    spacing: 8

                    Icon {
                        name: "search"
                        size: 30
                        color: theme.outline
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Text {
                        text: "Nenhum app encontrado"
                        color: theme.text
                        font.pixelSize: 13
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Text {
                        text: "Tente outra busca ou categoria"
                        color: theme.subtext
                        font.pixelSize: 11
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Rectangle {
                        width: 132
                        height: 44
                        radius: theme.radius
                        color: theme.accent
                        Text {
                            anchors.centerIn: parent
                            text: "Limpar filtro"
                            color: "#FFFFFF"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: store.clearFilter()
                            Accessible.name: "Limpar filtro"
                            Accessible.role: Accessible.Button
                            activeFocusOnTab: true
                            Keys.onReturnPressed: store.clearFilter()
                        }
                    }
                }
            }
        }

        // ---------------------------------------------------------- detail
        Flickable {
            anchors.fill: parent
            visible: store.detail && store.selected !== null
            contentWidth: width
            contentHeight: detailColumn.height + 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: detailColumn
                x: 16
                y: 4
                width: parent.width - 32
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: 100
                    radius: theme.radius
                    color: theme.container

                    AppIcon {
                        x: 12
                        y: 14
                        size: 72
                        appId: store.selected ? store.selected.id : ""
                        glyph: store.selected ? store.glyphOf(store.selected) : "grid"
                        tint: store.selected ? (store.selected.tint || theme.accent) : theme.accent
                        tint2: Qt.darker(store.selected ? (store.selected.tint || theme.accent) : theme.accent, 1.5)
                    }

                    Column {
                        x: 96
                        y: 14
                        width: parent.width - 110
                        spacing: 4
                        Text {
                            width: parent.width
                            text: store.selected ? store.selected.name : ""
                            color: theme.text
                            font.pixelSize: 14
                            font.bold: true
                            wrapMode: Text.Wrap
                        }
                        Text {
                            width: parent.width
                            text: store.selected ? (store.selected.category + " · v" + store.selected.version) : ""
                            color: theme.accent
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: store.selected ? (store.selected.size + " KB · RAM " + store.selected.ram + " MB") : ""
                            color: theme.subtext
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: store.selected ? store.selected.description : ""
                    color: theme.text
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    lineHeight: 1.25
                }

                Text {
                    width: parent.width
                    text: "Hospedado na VPS · baixado e extraído somente quando instalado."
                    color: theme.subtext
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                // ------------------------------------------------ manifest
                Rectangle {
                    width: parent.width
                    height: manifestColumn.height + 24
                    radius: theme.radius
                    color: theme.container
                    border.width: 1
                    border.color: theme.border

                    Column {
                        id: manifestColumn
                        x: 12
                        y: 12
                        width: parent.width - 24
                        spacing: 6

                        Row {
                            width: parent.width
                            spacing: 6

                            Text {
                                text: "Manifesto"
                                color: theme.text
                                font.pixelSize: 13
                                font.bold: true
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Rectangle {
                                radius: theme.radius
                                color: theme.accent
                                height: 22
                                width: badge.implicitWidth + 12
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    id: badge
                                    anchors.centerIn: parent
                                    text: "v" + (store.selectedManifest.version || store.selected.version || "?")
                                    color: "#FFFFFF"
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                            }
                            Text {
                                visible: typeof sys.manifestVersion === "number" && sys.manifestVersion > 0
                                text: "formato " + sys.manifestVersion
                                color: theme.outline
                                font.pixelSize: 11
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            width: parent.width
                            text: "Versão mínima: " + (store.selectedManifest.minOsVersion || "1.0")
                            color: theme.subtext
                            font.pixelSize: 11
                        }

                        Text {
                            visible: store.changelogOf(store.selectedManifest) !== ""
                            width: parent.width
                            text: "Novidades: " + store.changelogOf(store.selectedManifest)
                            color: theme.text
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: store.dependencyList(store.selectedManifest).length > 0
                            width: parent.width
                            text: "Dependências: "
                                + store.dependencyList(store.selectedManifest).join(", ")
                            color: theme.subtext
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }

                        Flow {
                            width: parent.width
                            spacing: 5

                            Repeater {
                                model: store.permissionList(store.selectedManifest)

                                delegate: Rectangle {
                                    width: permLabel.implicitWidth + 24
                                    height: 26
                                    radius: theme.radius
                                    color: store.hasPermission(store.permissionLabel(modelData))
                                        ? Qt.rgba(0.27, 0.85, 0.53, 0.15)
                                        : Qt.rgba(1, 0.62, 0.25, 0.14)

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 4

                                        Icon {
                                            name: store.hasPermission(store.permissionLabel(modelData))
                                                ? "check" : "lock"
                                            size: 12
                                            color: store.hasPermission(store.permissionLabel(modelData))
                                                ? theme.green : theme.orange
                                        }
                                        Text {
                                            id: permLabel
                                            text: store.permissionLabel(modelData)
                                            color: store.hasPermission(store.permissionLabel(modelData))
                                                ? theme.green : theme.orange
                                            font.pixelSize: 11
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: store.missingPermission()
                            width: parent.width
                            text: "Algumas permissões ainda não foram concedidas. Toque em Ver permissões para detalhes."
                            color: theme.orange
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }

                        Rectangle {
                            width: parent.width
                            height: 44
                            radius: theme.radius
                            color: theme.fill

                            Text {
                                anchors.centerIn: parent
                                text: "Ver permissões"
                                color: theme.blue
                                font.pixelSize: 13
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: permissionsSheet.open = true
                                Accessible.name: "Ver permissões do app"
                                Accessible.role: Accessible.Button
                                activeFocusOnTab: store.detail
                                Keys.onReturnPressed: permissionsSheet.open = true
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.accent
                    opacity: sys.storeBusy ? 0.6 : 1

                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        LoadingSpinner { running: sys.storeBusy; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: sys.storeBusy ? (sys.storeProgressValue + "% · " + sys.storeMessage)
                                                : (store.selected && store.selected.installed ? "Abrir" : "Obter / Instalar")
                            color: "white"
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                            width: Math.min(230, detailColumn.width - 50)
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (sys.storeBusy || store.selected === null) return
                            if (store.selected.installed)
                                store.openSelected(store.selected.id)
                            else
                                store.requestInstall(store.selected)
                        }
                        Accessible.name: store.selected && store.selected.installed ? "Abrir app" : "Obter e instalar"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: store.detail
                        Keys.onReturnPressed: {
                            if (sys.storeBusy || store.selected === null) return
                            if (store.selected.installed) store.openSelected(store.selected.id)
                            else store.requestInstall(store.selected)
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 5
                    radius: theme.radius
                    color: theme.container
                    visible: sys.storeBusy
                    Rectangle {
                        width: parent.width * sys.storeProgressValue / 100
                        height: parent.height
                        radius: theme.radius
                        color: theme.accent
                        Behavior on width { NumberAnimation { duration: sys.ecoMode ? 80 : 160 } }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: theme.radius
                    color: theme.container
                    border.width: 1
                    border.color: theme.border
                    visible: store.selected && store.selected.installed
                    Text {
                        anchors.centerIn: parent
                        text: "Desinstalar"
                        color: theme.red
                        font.pixelSize: 13
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (sys.storeBusy || store.selected === null) return
                            store.confirmUninstall(store.selected.id, store.selected.name)
                        }
                        Accessible.name: "Desinstalar app"
                        Accessible.role: Accessible.Button
                        activeFocusOnTab: store.detail && store.selected && store.selected.installed
                    }
                }
            }
        }
    }

    ModalSheet {
        id: dependencySheet
        anchors.fill: parent
        z: 13
        title: "Confirmar instalação"
        subtitle: store.pendingName
        onDismissed: store.pendingInstallId = ""

        Column {
            anchors.fill: parent
            spacing: 8

            Text {
                width: parent.width
                text: "O ArchyOS baixa só o app. Estes itens entram junto:"
                color: theme.subtext
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }

            Text {
                visible: store.pendingPackages.length > 0
                width: parent.width
                text: "Pacotes do Arch: " + store.pendingPackages.join(", ")
                color: theme.text
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }

            Text {
                visible: store.pendingDependencies.length > 0
                width: parent.width
                text: "Apps necessários: " + store.pendingDependencies.join(", ")
                color: theme.text
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }

            Text {
                visible: store.pendingPackages.length > 0
                width: parent.width
                text: "Os pacotes são instalados com pacman -S --noconfirm durante a instalação."
                color: theme.outline
                font.pixelSize: 10
                wrapMode: Text.WordWrap
            }

            Row {
                width: parent.width
                height: 44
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
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: dependencySheet.close()
                        Accessible.name: "Cancelar instalação"
                        Accessible.role: Accessible.Button
                    }
                }

                Rectangle {
                    width: (parent.width - 8) / 2
                    height: 44
                    radius: theme.radius
                    color: theme.accent

                    Text {
                        anchors.centerIn: parent
                        text: "Aceitar"
                        color: "#FFFFFF"
                        font.pixelSize: 12
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: store.acceptDependencies()
                        Accessible.name: "Aceitar dependências e instalar"
                        Accessible.role: Accessible.Button
                    }
                }
            }
        }
    }

    PermissionsSheet {
        id: permissionsSheet
        anchors.fill: parent
        z: 12
        appId: store.selected ? store.selected.id : ""
        appName: store.selected ? store.selected.name : ""
        capabilities: store.permissionList(store.selectedManifest)
        onDismissed: permissionsSheet.open = false
    }

    PowerDialog {
        id: uninstallConfirm
        anchors.fill: parent
        z: 10
        onAction: (name) => {
            if (name === "UNINSTALL" && store.pendingUninstallId !== "") {
                sys.storeUninstall(store.pendingUninstallId)
                store.detail = false
                store.selected = null
            }
            store.pendingUninstallId = ""
            uninstallConfirm.open = false
        }
        onDismissed: {
            store.pendingUninstallId = ""
            uninstallConfirm.open = false
        }
    }
}
