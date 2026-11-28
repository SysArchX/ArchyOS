from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot
from PySide6.QtGui import QColor

# iOS 18 dark mode: true black chrome, #1C1C1E grouped cards and the system
# accent colours.  The palettes are the wallpaper presets (deep iOS gradients).
PALETTES = [
    {
        "name": "Indigo",
        "accent": "#5E5CE6",
        "wallTop": "#1D1B4B",
        "wallMid": "#2B1A55",
        "wallBottom": "#05060C",
    },
    {
        "name": "Meia-noite",
        "accent": "#0A84FF",
        "wallTop": "#0B1B3A",
        "wallMid": "#101A3D",
        "wallBottom": "#04060B",
    },
    {
        "name": "Magenta",
        "accent": "#BF5AF2",
        "wallTop": "#2E0F33",
        "wallMid": "#1C1240",
        "wallBottom": "#05060A",
    },
    {
        "name": "Ciano",
        "accent": "#32ADE6",
        "wallTop": "#062A33",
        "wallMid": "#0A1830",
        "wallBottom": "#03060A",
    },
]


def _rgba(hex_color, alpha):
    color = QColor(hex_color)
    color.setAlpha(alpha)
    return color


class Theme(QObject):
    changed = Signal()

    def __init__(self, config):
        super().__init__()
        self._cfg = config
        try:
            self._index = int(config.get("theme", 0)) % len(PALETTES)
        except Exception:
            self._index = 0
        wall = config.get("wallpaper")
        if not isinstance(wall, dict):
            wall = {}
        self._wall_kind = str(wall.get("kind", "gradient"))
        if self._wall_kind not in ("gradient", "image"):
            self._wall_kind = "gradient"
        self._wall_value = str(wall.get("value", "0"))[:240]

        # Auto-theme writes the palette index back to config from the bridge.
        # Polling keeps an already-running Theme in sync without a QML wiring
        # change, and is a no-op when nothing changed.
        self._sync_timer = QTimer(self)
        self._sync_timer.timeout.connect(self._sync_from_config)
        self._sync_timer.start(30_000)

    def _sync_from_config(self):
        try:
            index = int(self._cfg.get("theme", 0)) % len(PALETTES)
        except (TypeError, ValueError):
            return
        if index != self._index:
            self._index = index
            self.changed.emit()

    def _hex(self, key):
        return PALETTES[self._index][key]

    def _color(self, key):
        return QColor(self._hex(key))

    # -- palette ---------------------------------------------------------
    @Property(int, notify=changed)
    def index(self):
        return self._index

    @Property(str, notify=changed)
    def name(self):
        return PALETTES[self._index]["name"]

    @Property("QVariantList", constant=True)
    def names(self):
        return [p["name"] for p in PALETTES]

    @Property("QVariantList", constant=True)
    def swatches(self):
        return [p["accent"] for p in PALETTES]

    @Property("QVariantList", constant=True)
    def wallpapers(self):
        return [
            {
                "name": p["name"],
                "accent": p["accent"],
                "top": p["wallTop"],
                "mid": p["wallMid"],
                "bottom": p["wallBottom"],
            }
            for p in PALETTES
        ]

    @Slot(int)
    def setPalette(self, index):
        index = int(index) % len(PALETTES)
        if index == self._index:
            return
        self._index = index
        self._cfg.set("theme", index)
        self.changed.emit()

    # -- wallpaper -------------------------------------------------------
    @Property(str, notify=changed)
    def wallpaperKind(self):
        return self._wall_kind

    @Property(str, notify=changed)
    def wallpaperValue(self):
        return self._wall_value

    @Slot(str, str)
    def setWallpaper(self, kind, value):
        if kind not in ("gradient", "image"):
            return
        self._wall_kind = kind
        self._wall_value = str(value)
        self._cfg.set("wallpaper", {"kind": kind, "value": str(value)})
        self.changed.emit()

    @Slot()
    def resetWallpaper(self):
        self.setWallpaper("gradient", "0")

    # -- surfaces --------------------------------------------------------
    @Property(QColor, constant=True)
    def bg(self):
        return QColor("#000000")

    @Property(QColor, constant=True)
    def surface(self):
        return QColor("#1C1C1E")

    @Property(QColor, notify=changed)
    def container(self):
        return QColor("#1C1C1E")

    @Property(QColor, notify=changed)
    def high(self):
        return QColor("#2C2C2E")

    @Property(QColor, notify=changed)
    def fill(self):
        return QColor("#3A3A3C")

    @Property(QColor, notify=changed)
    def chrome(self):
        return _rgba("#1C1C1E", 235)

    @Property(QColor, notify=changed)
    def dock(self):
        # #731C1C1E - the iOS 18 frosted dock plate.
        return _rgba("#1C1C1E", 115)

    @Property(QColor, notify=changed)
    def curtain(self):
        # #EB141416 - Control/Notification Center backdrop.
        return _rgba("#141416", 235)

    @Property(QColor, notify=changed)
    def separator(self):
        return _rgba("#545458", 160)

    @Property(QColor, notify=changed)
    def primary(self):
        return QColor("#0A84FF")

    @Property(QColor, notify=changed)
    def onPrimary(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def primaryContainer(self):
        return QColor("#0A84FF")

    @Property(QColor, notify=changed)
    def onPrimaryContainer(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def secondaryContainer(self):
        return QColor("#1C1C1E")

    @Property(QColor, notify=changed)
    def onSecondaryContainer(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def tertiaryContainer(self):
        return QColor("#3A1D1F")

    @Property(QColor, notify=changed)
    def onTertiaryContainer(self):
        return QColor("#FF453A")

    @Property(QColor, notify=changed)
    def text(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def subtext(self):
        return _rgba("#EBEBF5", 155)

    @Property(QColor, notify=changed)
    def outline(self):
        return QColor("#8E8E93")

    @Property(QColor, notify=changed)
    def accent(self):
        return self._color("accent")

    @Property(QColor, constant=True)
    def blue(self):
        return QColor("#0A84FF")

    @Property(QColor, constant=True)
    def green(self):
        return QColor("#30D158")

    @Property(QColor, constant=True)
    def red(self):
        return QColor("#FF453A")

    @Property(QColor, constant=True)
    def orange(self):
        return QColor("#FF9F0A")

    @Property(QColor, constant=True)
    def yellow(self):
        return QColor("#FFD60A")

    @Property(QColor, constant=True)
    def purple(self):
        return QColor("#BF5AF2")

    @Property(QColor, constant=True)
    def teal(self):
        return QColor("#64D2FF")

    @Property(QColor, constant=True)
    def indigo(self):
        return QColor("#5E5CE6")

    @Property(QColor, constant=True)
    def pink(self):
        return QColor("#FF375F")

    @Property(QColor, constant=True)
    def gray(self):
        return QColor("#8E8E93")

    @Property(QColor, notify=changed)
    def wallTop(self):
        return self._color("wallTop")

    @Property(QColor, notify=changed)
    def wallMid(self):
        return self._color("wallMid")

    @Property(QColor, notify=changed)
    def wallBottom(self):
        return self._color("wallBottom")
