import QtQuick
import "../ui"

// Thin wrapper around the same Wi-Fi panel used by Ajustes > Wi-Fi.  Keeping
// one implementation avoids the duplicated network lists drifting apart.
Item {
    id: wifi
    objectName: "wifiApp"

    signal backRequested()
    signal inputFocus(var field)
    signal dismissKeyboard()

    function goBack() {
        if (panel.closeSheet())
            return
        wifi.backRequested()
    }

    function scan() {
        panel.scan()
    }

    ArchyPage {
        anchors.fill: parent
        largeTitle: "Wi-Fi"
        backLabel: "Início"
        onBackRequested: wifi.goBack()

        WifiPanel {
            id: panel
            anchors.fill: parent
            onInputFocus: (field) => wifi.inputFocus(field)
            onDismissKeyboard: wifi.dismissKeyboard()
        }
    }
}
