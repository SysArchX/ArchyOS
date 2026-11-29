from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot
from PySide6.QtGui import QColor

# Archy OS identity: "Chapa".
#
# The shell is read as a control panel bolted onto the board: graphite plates,
# silkscreen labels, 1 px rules and one LED accent.  The three directions below
# share that grammar and only change the light in the panel, so switching one
# re-tints the whole system without touching layout.
PALETTES = [
    {
        "name": "Cobre",
        "accent": "#D2743A",
        "deep": "#3B241A",
        "wallTop": "#191410",
        "wallMid": "#0E0C0A",
        "wallBottom": "#070708",
    },
    {
        "name": "Fósforo",
        "accent": "#9DBE5C",
        "deep": "#28331B",
        "wallTop": "#141812",
        "wallMid": "#0B0F0B",
        "wallBottom": "#060806",
    },
    {
        "name": "Cobalto",
        "accent": "#6D9BD8",
        "deep": "#1C2A3A",
        "wallTop": "#111823",
        "wallMid": "#090F17",
        "wallBottom": "#06090D",
    },
]

# One shared graphite stack for every direction.  Slightly warm so the bone
# text and the copper plate do not read as a default dark theme.
BG = "#08090B"
SURFACE = "#0E1013"
CONTAINER = "#14171B"
HIGH = "#1B1F25"
FILL = "#242931"
TEXT = "#F2EEE3"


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

    # -- direction -------------------------------------------------------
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
        return QColor(BG)

    @Property(QColor, constant=True)
    def surface(self):
        return QColor(SURFACE)

    @Property(QColor, notify=changed)
    def container(self):
        return QColor(CONTAINER)

    @Property(QColor, notify=changed)
    def high(self):
        return QColor(HIGH)

    @Property(QColor, notify=changed)
    def fill(self):
        return QColor(FILL)

    @Property(QColor, notify=changed)
    def chrome(self):
        return _rgba(SURFACE, 236)

    @Property(QColor, notify=changed)
    def dock(self):
        # Dock and bottom rail: closed graphite plate, no glass blur.
        return _rgba(CONTAINER, 244)

    @Property(QColor, notify=changed)
    def curtain(self):
        return _rgba(SURFACE, 250)

    @Property(QColor, notify=changed)
    def separator(self):
        return _rgba(TEXT, 62)

    @Property(QColor, notify=changed)
    def scrim(self):
        return _rgba(BG, 214)

    # -- geometry --------------------------------------------------------
    @Property(int, notify=changed)
    def radius(self):
        return 4

    @Property(int, notify=changed)
    def panelRadius(self):
        return 6

    # Silkscreen metrics: one micro size and one tracking for every caps label
    # in the system, so headers, rails and buttons share one voice.
    @Property(int, notify=changed)
    def microSize(self):
        return 9

    @Property(float, notify=changed)
    def capsSpacing(self):
        return 1.15

    # Keyed plate: two opposite corners chamfered, the other two lightly
    # rounded.  Fractions of the shorter side, matching packaging/build_icons.py.
    @Property(float, notify=changed)
    def chipChamfer(self):
        return 0.18

    @Property(float, notify=changed)
    def chipCorner(self):
        return 0.05

    # -- strokes ---------------------------------------------------------
    @Property(QColor, notify=changed)
    def border(self):
        return _rgba(TEXT, 26)

    @Property(QColor, notify=changed)
    def hairline(self):
        return _rgba(TEXT, 40)

    @Property(QColor, notify=changed)
    def press(self):
        return _rgba(TEXT, 15)

    # -- accent ----------------------------------------------------------
    @Property(QColor, notify=changed)
    def primary(self):
        return self._color("accent")

    @Property(QColor, notify=changed)
    def onPrimary(self):
        return QColor("#0A0B0D")

    @Property(QColor, notify=changed)
    def primaryContainer(self):
        return self._color("deep")

    @Property(QColor, notify=changed)
    def onPrimaryContainer(self):
        return QColor(TEXT)

    @Property(QColor, notify=changed)
    def secondaryContainer(self):
        return QColor(CONTAINER)

    @Property(QColor, notify=changed)
    def onSecondaryContainer(self):
        return QColor(TEXT)

    @Property(QColor, notify=changed)
    def tertiaryContainer(self):
        return QColor("#2A1A17")

    @Property(QColor, notify=changed)
    def onTertiaryContainer(self):
        return QColor("#CE6450")

    @Property(QColor, notify=changed)
    def glow(self):
        return _rgba(self._hex("accent"), 44)

    # -- type ------------------------------------------------------------
    @Property(QColor, notify=changed)
    def text(self):
        return QColor(TEXT)

    @Property(QColor, notify=changed)
    def subtext(self):
        return _rgba(TEXT, 172)

    @Property(QColor, notify=changed)
    def outline(self):
        return QColor("#8A9099")

    @Property(QColor, notify=changed)
    def accent(self):
        return self._color("accent")

    @Property(QColor, notify=changed)
    def blue(self):
        return self._color("accent")

    @Property(QColor, constant=True)
    def green(self):
        return QColor("#8FAF74")

    @Property(QColor, constant=True)
    def red(self):
        return QColor("#CE6450")

    @Property(QColor, constant=True)
    def orange(self):
        return QColor("#D2743A")

    @Property(QColor, constant=True)
    def yellow(self):
        return QColor("#D8B45C")

    @Property(QColor, constant=True)
    def purple(self):
        return QColor("#9385AE")

    @Property(QColor, constant=True)
    def teal(self):
        return QColor("#6E9E96")

    @Property(QColor, constant=True)
    def indigo(self):
        return QColor("#6C7F96")

    @Property(QColor, constant=True)
    def pink(self):
        return QColor("#C08A86")

    @Property(QColor, constant=True)
    def gray(self):
        return QColor("#8A9099")

    # -- wallpaper -------------------------------------------------------
    @Property(QColor, notify=changed)
    def wallTop(self):
        return self._color("wallTop")

    @Property(QColor, notify=changed)
    def wallMid(self):
        return self._color("wallMid")

    @Property(QColor, notify=changed)
    def wallBottom(self):
        return self._color("wallBottom")
