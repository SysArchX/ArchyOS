from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot
from PySide6.QtGui import QColor

# Archy OS identity: graphite surfaces and warm/cool local accents.  The
# palettes are original wallpaper presets, not borrowed platform themes.
PALETTES = [
    {
        "name": "Cobre",
        "accent": "#C98241",
        "wallTop": "#241B16",
        "wallMid": "#1A1512",
        "wallBottom": "#101013",
    },
    {
        "name": "Turquesa",
        "accent": "#7FB3B3",
        "wallTop": "#162526",
        "wallMid": "#101B1D",
        "wallBottom": "#0C1113",
    },
    {
        "name": "Oliva",
        "accent": "#A9B969",
        "wallTop": "#20261A",
        "wallMid": "#171B13",
        "wallBottom": "#0E110C",
    },
    {
        "name": "Cardume",
        "accent": "#6E9FD1",
        "wallTop": "#18222E",
        "wallMid": "#101821",
        "wallBottom": "#0B0F14",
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
        return QColor("#09090B")

    @Property(QColor, constant=True)
    def surface(self):
        return QColor("#111114")

    @Property(QColor, notify=changed)
    def container(self):
        return QColor("#17171B")

    @Property(QColor, notify=changed)
    def high(self):
        return QColor("#202026")

    @Property(QColor, notify=changed)
    def fill(self):
        return QColor("#2B2B33")

    @Property(QColor, notify=changed)
    def chrome(self):
        return _rgba("#111114", 235)

    @Property(QColor, notify=changed)
    def dock(self):
        # Superfície do painel inferior: grafite fechado com leve transparência.
        return _rgba("#17171B", 235)

    @Property(QColor, notify=changed)
    def curtain(self):
        # Fundo dos painéis de avisos e controles.
        return _rgba("#111114", 250)

    @Property(QColor, notify=changed)
    def separator(self):
        return _rgba("#3A3A42", 190)

    @Property(int, notify=changed)
    def radius(self):
        return 6

    @Property(int, notify=changed)
    def panelRadius(self):
        return 8

    @Property(QColor, notify=changed)
    def border(self):
        return _rgba("#FFFFFF", 26)

    @Property(QColor, notify=changed)
    def press(self):
        return _rgba("#FFFFFF", 14)

    @Property(QColor, notify=changed)
    def primary(self):
        return QColor("#A9652F")

    @Property(QColor, notify=changed)
    def onPrimary(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def primaryContainer(self):
        return QColor("#A9652F")

    @Property(QColor, notify=changed)
    def onPrimaryContainer(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def secondaryContainer(self):
        return QColor("#111114")

    @Property(QColor, notify=changed)
    def onSecondaryContainer(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def tertiaryContainer(self):
        return QColor("#2A1E18")

    @Property(QColor, notify=changed)
    def onTertiaryContainer(self):
        return QColor("#D96A5A")

    @Property(QColor, notify=changed)
    def text(self):
        return QColor("#FFFFFF")

    @Property(QColor, notify=changed)
    def subtext(self):
        return _rgba("#E6E7EA", 165)

    @Property(QColor, notify=changed)
    def outline(self):
        return QColor("#8B8F98")

    @Property(QColor, notify=changed)
    def accent(self):
        return self._color("accent")

    @Property(QColor, constant=True)
    def blue(self):
        return QColor("#A9652F")

    @Property(QColor, constant=True)
    def green(self):
        return QColor("#8FBF87")

    @Property(QColor, constant=True)
    def red(self):
        return QColor("#D96A5A")

    @Property(QColor, constant=True)
    def orange(self):
        return QColor("#C98241")

    @Property(QColor, constant=True)
    def yellow(self):
        return QColor("#E4B45C")

    @Property(QColor, constant=True)
    def purple(self):
        return QColor("#8A789C")

    @Property(QColor, constant=True)
    def teal(self):
        return QColor("#7FB3B3")

    @Property(QColor, constant=True)
    def indigo(self):
        return QColor("#6E8391")

    @Property(QColor, constant=True)
    def pink(self):
        return QColor("#C97E85")

    @Property(QColor, constant=True)
    def gray(self):
        return QColor("#8B8F98")

    @Property(QColor, notify=changed)
    def wallTop(self):
        return self._color("wallTop")

    @Property(QColor, notify=changed)
    def wallMid(self):
        return self._color("wallMid")

    @Property(QColor, notify=changed)
    def wallBottom(self):
        return self._color("wallBottom")
