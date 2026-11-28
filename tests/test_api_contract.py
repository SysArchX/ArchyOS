"""Contract gate between QML and the Python sys bridge.

The QML agents and the backend agents work in parallel. This test makes any
missing property/slot explicit before a release image is built.
"""

import unittest

from backend.bridge import Bridge


PROPERTIES_1_6 = (
    "manifestVersion",
    "activeApp",
    "onboardingComplete",
    "safeMode",
    "updateState",
    "updateInfo",
)

SLOTS_1_6 = (
    "appManifest",
    "appPermission",
    "featureEnabled",
    "completeOnboarding",
    "rebootSafeMode",
    "prepareSystemUpdate",
    "applySystemUpdate",
    "rollbackSystemUpdate",
    "setFeatureFlag",
)

PROPERTIES_7_35 = (
    "calibrationPoints",
    "brightness",
    "hardwareTests",
    "widgetsEnabled",
    "widgetData",
    "notifications",
    "penGesturesEnabled",
    "penButtonAvailable",
    "storeFavorites",
    "recentInstalled",
    "storeCollections",
    "offlineCacheEnabled",
    "totpAccounts",
    "backupRetention",
    "automations",
    "alertRules",
    "powerProfile",
    "screenshots",
    "releaseNotes",
    "fullscreenApps",
    "fullscreenShortcut",
    "keyboardMode",
)

SLOTS_7_35 = (
    "addCalibrationPoint",
    "resetCalibration",
    "applyCalibration",
    "setBrightness",
    "runHardwareTest",
    "hardwareReport",
    "spotlight",
    "notificationAction",
    "dismissNotification",
    "clearNotifications",
    "postNotification",
    "noteHistory",
    "restoreNoteVersion",
    "trashList",
    "moveToTrash",
    "restoreFromTrash",
    "emptyTrash",
    "setPenGesturesEnabled",
    "penGesture",
    "toggleFavorite",
    "setOfflineCacheEnabled",
    "dependencyPrompt",
    "confirmDependencies",
    "recoveryCodes",
    "regenerateRecoveryCodes",
    "redeemRecoveryCode",
    "addTotpAccount",
    "removeTotpAccount",
    "totpCode",
    "restorePreview",
    "applySelectiveRestore",
    "setBackupRetention",
    "addAutomation",
    "removeAutomation",
    "runAutomations",
    "evaluateAutomation",
    "setAlertRule",
    "setPowerProfile",
    "logs",
    "exportLogs",
    "takeScreenshot",
    "generateReleaseNotes",
    "requestFullscreen",
    "exitFullscreen",
    "setKeyboardMode",
    "keyboardSuggestions",
)


UI_UPDATE_PROPERTIES = (
    "uiUpdateState",
    "uiUpdateInfo",
    "uiUpdateAvailable",
    "uiUpdateSlots",
    "uiUpdateError",
)

UI_UPDATE_SLOTS = (
    "checkSystemUpdate",
    "checkUiUpdate",
    "prepareUiUpdate",
    "applyUiUpdate",
    "rollbackUiUpdate",
)

NEW_PROPERTIES = (
    "mailAccounts",
    "mailMessages",
    "browserBookmarks",
    "browserHome",
    "taxBrackets",
    "packages",
    "torrents",
    "stopwatchState",
    "displayFirmware",
    "fonts",
    "currentFont",
    "autoTheme",
    "photoClusters",
    "musicQueue",
    "processList",
    "networkConnections",
)

NEW_SLOTS = (
    "appData",
    "appAction",
    "addMailAccount",
    "syncMail",
    "sendMail",
    "addBookmark",
    "removeBookmark",
    "browserSearch",
    "hashText",
    "hashFile",
    "calcTax",
    "packageAction",
    "addTorrent",
    "torrentAction",
    "startStopwatch",
    "pauseStopwatch",
    "resetStopwatch",
    "lapStopwatch",
    "flashDisplayFirmware",
    "setFont",
    "setAutoTheme",
    "scanGallery",
    "musicPlay",
    "musicNext",
    "musicPrev",
    "musicShuffle",
    "musicRepeat",
    "refreshDiagnostics",
)


class ApiContractTests(unittest.TestCase):
    def test_bridge_exposes_contract(self):
        missing = [name for name in PROPERTIES_1_6 + SLOTS_1_6
                   if not hasattr(Bridge, name)]
        self.assertEqual(missing, [], f"itens 1-6 ausentes: {missing}")

    def test_bridge_exposes_followup_contract(self):
        missing = [name for name in PROPERTIES_7_35 + SLOTS_7_35
                   if not hasattr(Bridge, name)]
        self.assertEqual(missing, [], f"itens 7-35 ausentes: {missing}")

    def test_bridge_exposes_new_batch_contract(self):
        missing = [name for name in NEW_PROPERTIES + NEW_SLOTS
                   if not hasattr(Bridge, name)]
        self.assertEqual(missing, [], f"novo lote ausente: {missing}")

    def test_bridge_exposes_lightweight_ui_update_contract(self):
        missing = [name for name in UI_UPDATE_PROPERTIES + UI_UPDATE_SLOTS
                   if not hasattr(Bridge, name)]
        self.assertEqual(missing, [], f"canal ArchyOS UI ausente: {missing}")


if __name__ == "__main__":
    unittest.main()
