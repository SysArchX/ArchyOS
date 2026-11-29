import ast
import base64
import binascii
import json
import math
import os
import pathlib
import platform
import random
import re
import shlex
import shutil
import subprocess
import time

from PySide6.QtCore import Property, QCoreApplication, QObject, QThread, QTimer, Signal, Slot

from . import flags as feature_flags
from . import onboarding as onboarding_service
from . import permissions as app_permissions
from . import safemode as safe_mode_service
from .alerts import AlertService
from .appfeatures import AppFeatureHub
from .automation import AutomationService
from .calibration import CalibrationService
from .cloud import CloudService
from .config import DATA_DIR, Config
from .display import DisplayService
from .flags import load as load_feature_flags
from .fs import ShareServer, ensure_allowed, list_dir, make_dir, read_text, rename
from .keyboard import KeyboardService
from .logs import LogService
from .manifest import MANIFEST_VERSION, merge_manifest
from .network import AUDIO_OUTPUTS, NetworkService, valid_ssid
from .notes import NotesStore
from .notifications import NotificationService
from .pen import PenService
from .power import PowerService
from .recovery import RecoveryService
from .release_notes import ReleaseNotesService
from .search import SearchService
from .securefs import (
    UnsafeInput,
    atomic_write_bytes,
    read_json,
    safe_path,
    safe_subpath,
    valid_app_id,
)
from .security import RateLimiter, hash_secret, verify_secret
from .selftest_hw import CHECKS as HW_CHECKS, HardwareSelfTest
from .shell import CommandRunner
from .store import BUILTIN_IDS, StoreService
from .system import AutoThemeService, DisplayFirmwareService, FontService, SystemMonitor
from .totp import TotpService
from .trash import TrashService
from .uiupdater import UiUpdateManager
from .updater import UpdateManager
from .vault import Vault
from .webdata import fetch as fetch_webdata
from .widgets import WidgetService

APP_DIR = pathlib.Path(__file__).resolve().parent.parent
APPS_ROOT = APP_DIR / "apps"
ICONS_ROOT = APP_DIR / "icons"

# Baked 108x108 tiles (see packaging/build_icons.py), one folder per palette
# direction so the icon accent follows the active theme.
APP_ICON_IDS = ("monitor", "files", "terminal", "wifi", "notes", "settings", "energy", "store")
# Every glyph name the catalogue and the .desktop scan can ask for.  A new app
# arrives with one of these names, so it gets a baked mark in the active
# direction instead of a generic fallback.
APP_ICON_GLYPHS = APP_ICON_IDS + (
    "grid", "image", "signal", "lock", "search", "key", "clock", "power",
)
APP_ICON_DIRECTIONS = ("cobre", "fosforo", "cobalto")
APP_ICONS = {app_id: ICONS_ROOT / "generated" / f"{app_id}.png" for app_id in APP_ICON_IDS}

FALLBACK_APPS = [
    {"id": "monitor", "name": "Monitor", "icon": "monitor", "tint": "#0A84FF", "ram": 21, "source": "apps/Monitor.qml"},
    {"id": "files", "name": "Arquivos", "icon": "files", "tint": "#32ADE6", "ram": 14, "source": "apps/Files.qml"},
    {"id": "terminal", "name": "Terminal", "icon": "terminal", "tint": "#3A3A3C", "ram": 10, "source": "apps/Terminal.qml"},
    {"id": "wifi", "name": "Wi-Fi", "icon": "wifi", "tint": "#32ADE6", "ram": 16, "source": "apps/Wifi.qml"},
    {"id": "notes", "name": "Notas", "icon": "notes", "tint": "#FFD60A", "ram": 9, "source": "apps/Notes.qml"},
    {"id": "settings", "name": "Ajustes", "icon": "settings", "tint": "#8E8E93", "ram": 13, "source": "apps/Settings.qml"},
    {"id": "energy", "name": "Energia", "icon": "power", "tint": "#FF453A", "ram": 8, "source": "apps/Energia.qml"},
    {"id": "store", "name": "ArchyOS Store", "icon": "apps", "tint": "#0A84FF", "ram": 18, "source": "apps/Store.qml"},
]

FACTORY_PINNED = ["monitor", "store", "energy"]
FACTORY_DOCK = ["files", "terminal", "notes", "settings"]

# Native commands launched by hosted apps or .desktop entries.  Everything else
# is refused instead of being handed to a shell.
COMMAND_ALLOWLIST = {
    "bash", "cmus", "docker", "evince", "feh", "ffplay", "firefox", "gimp",
    "journalctl", "micro", "mpv", "nmap", "pcmanfm", "retroarch", "ssh",
    "systemctl", "tar", "chromium", "chromium-browser", "google-chrome",
    "libreoffice", "thunderbird", "vlc", "xterm", "code",
}

VAULT_AUTH_TTL = 300.0
MAX_CALC_LENGTH = 200
MAX_CALC_NODES = 120
MAX_CALC_DEPTH = 24


def _argv_for_command(command):
    """Turn a trusted catalog/.desktop command into a safe argv list."""
    try:
        tokens = shlex.split(str(command or "").strip())
    except ValueError:
        return []
    if not tokens:
        return []
    while tokens[0] == "env" and len(tokens) > 1 and "=" in tokens[1]:
        tokens = tokens[2:]
    if not tokens or os.path.basename(tokens[0]) not in COMMAND_ALLOWLIST:
        return []
    executable = shutil.which(tokens[0])
    if not executable:
        return []
    return [executable] + tokens[1:]


def _calculate(expression):
    """Evaluate basic math without eval(), with hard size/exponent limits."""
    expression = str(expression or "")
    if not expression or len(expression) > MAX_CALC_LENGTH:
        raise ValueError("expressao muito longa")
    tree = ast.parse(expression, mode="eval")
    if sum(1 for _ in ast.walk(tree)) > MAX_CALC_NODES:
        raise ValueError("expressao complexa demais")

    binary = {
        ast.Add: lambda a, b: a + b,
        ast.Sub: lambda a, b: a - b,
        ast.Mult: lambda a, b: a * b,
        ast.Div: lambda a, b: a / b,
        ast.Pow: lambda a, b: a ** b,
        ast.Mod: lambda a, b: a % b,
    }
    unary = {ast.UAdd: lambda a: a, ast.USub: lambda a: -a}
    functions = {
        "sqrt": math.sqrt,
        "sin": math.sin,
        "cos": math.cos,
        "tan": math.tan,
        "log": math.log,
        "log10": math.log10,
        "abs": abs,
        "round": round,
    }
    constants = {"pi": math.pi, "e": math.e}

    def visit(node, depth=0):
        if depth > MAX_CALC_DEPTH:
            raise ValueError("expressao profunda demais")
        if isinstance(node, ast.Expression):
            return visit(node.body, depth + 1)
        if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)):
            if abs(node.value) > 1e12:
                raise ValueError("numero muito grande")
            return node.value
        if isinstance(node, ast.Name) and node.id in constants:
            return constants[node.id]
        if isinstance(node, ast.BinOp) and type(node.op) in binary:
            left = visit(node.left, depth + 1)
            right = visit(node.right, depth + 1)
            if isinstance(node.op, ast.Pow):
                if abs(right) > 64 or abs(left) > 1e6:
                    raise ValueError("expoente fora do limite")
            if isinstance(node.op, ast.Mod) and right == 0:
                raise ValueError("divisao por zero")
            value = binary[type(node.op)](left, right)
            if not math.isfinite(float(value)) or abs(float(value)) > 1e100:
                raise ValueError("resultado fora do limite")
            return value
        if isinstance(node, ast.UnaryOp) and type(node.op) in unary:
            return unary[type(node.op)](visit(node.operand, depth + 1))
        if (
            isinstance(node, ast.Call)
            and isinstance(node.func, ast.Name)
            and not node.keywords
        ):
            fn = functions.get(node.func.id)
            if fn:
                return fn(*[visit(arg, depth + 1) for arg in node.args])
        raise ValueError("expressao invalida")

    value = visit(tree)
    return round(float(value), 10)


def _load_native_apps():
    """Read apps/*/manifest.json so the catalog lives with each app."""
    discovered = []
    for manifest in sorted(APPS_ROOT.glob("*/manifest.json")):
        try:
            meta, ok = read_json(manifest, None)
            if not ok or not isinstance(meta, dict):
                continue
            parent_id = manifest.parent.name
            app_id = str(meta.get("id") or parent_id)
            if not valid_app_id(app_id):
                app_id = parent_id if valid_app_id(parent_id) else ""
            if not app_id:
                continue
            icon = str(meta.get("icon") or "grid")
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}", icon):
                icon = "grid"
            tint = str(meta.get("tint") or "#CBD2E0")
            if not re.fullmatch(r"#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?", tint):
                tint = "#CBD2E0"
            try:
                ram = max(1, min(512, int(meta.get("ram") or 12)))
            except (TypeError, ValueError):
                ram = 12
            source = str(meta.get("source") or f"apps/{parent_id}.qml")
            if not re.fullmatch(r"apps/[A-Za-z0-9_./-]{1,120}\.qml", source):
                source = f"apps/{parent_id}.qml"
            try:
                safe_subpath(APP_DIR, source)
            except UnsafeInput:
                source = f"apps/{parent_id}.qml"
            discovered.append(
                {
                    "id": app_id,
                    "name": str(meta.get("name") or app_id.title())[:60],
                    "icon": icon,
                    "tint": tint,
                    "ram": ram,
                    "source": source,
                }
            )
        except Exception:
            continue
    return discovered or FALLBACK_APPS


APPS = _load_native_apps()
APP_RAM = {app["id"]: app["ram"] for app in APPS}


def _queue_for_action(action):
    if action in ("refresh", "install", "uninstall"):
        return "store"
    if action in ("backup", "restore", "cloudstatus"):
        return "cloud"
    if action == "wifiscan":
        return "wifi"
    if action in ("updatecheck", "updatecheckquiet", "updatedownload"):
        return "updates"
    return "fetch"


class BridgeWorker(QObject):
    """Runs Store/Cloud/fetch/Wi-Fi work off the QML thread."""

    finished = Signal(bool, str)
    progress = Signal(int, str)
    dataReady = Signal(str, str)
    wifiReady = Signal("QVariantList")
    updateResult = Signal(bool, str)

    def __init__(self, bridge, action, app_id="", parent=None):
        super().__init__(parent)
        self.bridge = bridge
        self.action = action
        self.app_id = app_id

    @Slot()
    def run(self):
        ok, message = True, ""
        try:
            if self.action == "refresh":
                self.bridge.store.refresh()
                message = self.bridge.store.message
            elif self.action == "install":
                ok, message = self.bridge.store.install(
                    self.app_id, lambda value, text: self.progress.emit(value, text)
                )
            elif self.action == "uninstall":
                ok, message = self.bridge.store.uninstall(self.app_id)
            elif self.action == "backup":
                ok, message = self.bridge.cloud.backup()
            elif self.action == "restore":
                ok, message = self.bridge.cloud.restore()
            elif self.action == "cloudstatus":
                status = self.bridge.cloud.status()
                self.bridge._cloud_status = status
                ok = bool(status.get("ok"))
                message = status.get("error", "")
            elif self.action == "wifiscan":
                self.wifiReady.emit(self.bridge.net.scan())
                message = ""
            elif self.action in ("updatecheck", "updatecheckquiet"):
                quiet = self.action == "updatecheckquiet"
                found = self.bridge._check_all_updates_sync(quiet=quiet)
                self.updateResult.emit(found, "checkquiet" if quiet else "check")
            elif self.action == "updatedownload":
                found = self.bridge._download_all_updates_sync()
                self.updateResult.emit(found, "download")
            elif self.action == "fetch":
                payload = fetch_webdata(self.app_id)
                self.dataReady.emit(self.app_id, json.dumps(payload, ensure_ascii=False))
                message = payload.get("updated", "")
        except Exception as exc:
            ok, message = False, str(exc)[:160]
        self.finished.emit(ok, message)


DESKTOP_DIRS = [
    pathlib.Path("/usr/share/applications"),
    pathlib.Path("/usr/local/share/applications"),
    pathlib.Path.home() / ".local/share/applications",
]

ICON_HINTS = (
    (("terminal", "shell", "console"), "terminal"),
    (("file", "folder", "nautilus", "thunar", "dolphin"), "files"),
    (("browser", "web", "firefox", "chromium"), "search"),
    (("image", "photo", "gimp"), "image"),
    (("audio", "video", "vlc", "music"), "signal"),
    (("network", "wifi", "bluetooth"), "wifi"),
    (("settings", "preferences", "control"), "settings"),
    (("text", "editor", "note", "code"), "notes"),
)


def _desktop_icon(name, categories):
    blob = f"{name} {categories}".lower()
    for words, icon in ICON_HINTS:
        if any(word in blob for word in words):
            return icon
    return "grid"


# Arch packages ship their artwork in the icon theme tree, not in the .desktop
# file.  The index below maps an icon name to the best file on disk, so an app
# installed from the repositories keeps its own icon instead of a generic glyph.
ICON_SUFFIXES = (".png", ".svg", ".xpm")
# Raster first: it always decodes with plain Qt.  A scalable SVG is used only
# when the package ships nothing else, so a missing QtSvg plugin never blanks an
# icon.
ICON_SIZES = ("512x512", "256x256", "128x128", "96x96", "64x64", "48x48", "32x32", "24x24", "22x22", "16x16", "scalable")


def _icon_roots():
    home = pathlib.Path.home()
    return (
        pathlib.Path("/usr/share/icons"),
        pathlib.Path("/usr/local/share/icons"),
        home / ".local/share/icons",
        home / ".icons",
    )


def _pixmap_roots():
    home = pathlib.Path.home()
    return (
        pathlib.Path("/usr/share/pixmaps"),
        pathlib.Path("/usr/local/share/pixmaps"),
        home / ".local/share/pixmaps",
    )


def _icon_score(path):
    """Largest raster wins; SVG and XPM are only picked when nothing else exists."""
    suffix = path.suffix.lower()
    if suffix == ".svg":
        return 12
    if suffix == ".png":
        for size in (512, 256, 128, 96, 64, 48, 32, 24, 22, 16):
            if f"{size}x{size}" in path.as_posix():
                return size
        return 20
    return 10


_ICON_INDEX = None


def _icon_index(rebuild=False):
    """icon name -> best file on disk.  One walk per process, symbolic skipped."""
    global _ICON_INDEX
    if _ICON_INDEX is not None and not rebuild:
        return _ICON_INDEX
    index = {}
    for root in _icon_roots() + _pixmap_roots():
        try:
            if not root.is_dir():
                continue
            for folder, subfolders, files in os.walk(root):
                subfolders[:] = [name for name in subfolders if name != "symbolic"]
                for name in files:
                    path = pathlib.Path(folder) / name
                    if path.suffix.lower() not in ICON_SUFFIXES:
                        continue
                    key = path.stem.lower()
                    best = index.get(key)
                    if best is None or _icon_score(path) > _icon_score(best):
                        index[key] = path
        except OSError:
            continue
    _ICON_INDEX = index
    return index


def _probe_icon(name):
    """Direct hit in hicolor or pixmaps; cheap enough to run before the walk."""
    for size in ICON_SIZES:
        for root in _icon_roots():
            base = root / "hicolor" / size
            for folder in (base / "apps", base):
                for suffix in ICON_SUFFIXES:
                    path = folder / (name + suffix)
                    if path.is_file():
                        return path
    for root in _pixmap_roots():
        for suffix in ICON_SUFFIXES:
            path = root / (name + suffix)
            if path.is_file():
                return path
    return None


def resolve_desktop_icon(value):
    """File on disk for a .desktop Icon= value, or None when it is missing."""
    value = str(value or "").strip().strip('"')
    if not value:
        return None
    absolute = pathlib.Path(value)
    if absolute.is_absolute() and absolute.suffix.lower() in ICON_SUFFIXES:
        return absolute if absolute.is_file() else None
    name = value.rsplit("/", 1)[-1]
    if "." in name:
        name = name.rsplit(".", 1)[0]
    name = name.strip().lower()
    if not re.fullmatch(r"[a-z0-9][a-z0-9._+-]{0,80}", name):
        return None
    # Most packages install into hicolor, so the index walk only runs for the
    # names that live in a full theme (Papirus, Adwaita, breeze).
    return _probe_icon(name) or _icon_index().get(name)


def _scan_desktop_apps(rebuild_icons=False):
    """Collect installed /usr/share/applications entries for the drawer."""
    found = []
    seen = set()
    if rebuild_icons:
        _icon_index(rebuild=True)
    for folder in DESKTOP_DIRS:
        try:
            files = sorted(folder.glob("*.desktop"))
        except Exception:
            continue
        for path in files:
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except Exception:
                continue
            data = {}
            inside = False
            for raw in text.splitlines():
                line = raw.strip()
                if line.startswith("["):
                    inside = line == "[Desktop Entry]"
                    continue
                if not inside or not line or line.startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                key = key.strip()
                if key in (
                    "Name",
                    "Exec",
                    "Icon",
                    "Type",
                    "NoDisplay",
                    "Hidden",
                    "Categories",
                    "Comment",
                ):
                    data.setdefault(key, value.strip())
            if data.get("Type", "Application") != "Application":
                continue
            if data.get("NoDisplay", "").lower() == "true":
                continue
            if data.get("Hidden", "").lower() == "true":
                continue
            name = data.get("Name", "").strip()
            command = re.sub(r"%[fFuUdDnNickvm]", "", data.get("Exec", "")).strip()
            if not name or not command or name in seen:
                continue
            seen.add(name)
            icon_file = resolve_desktop_icon(data.get("Icon", ""))
            found.append(
                {
                    "id": "ext:" + path.stem,
                    "name": name,
                    "icon": _desktop_icon(name + " " + data.get("Icon", ""), data.get("Categories", "")),
                    "tint": "#B9C4D4",
                    "external": True,
                    "exec": command,
                    "path": str(path),
                    "iconPath": icon_file.as_posix() if icon_file else "",
                    "comment": data.get("Comment", "Aplicativo do sistema"),
                }
            )
    found.sort(key=lambda item: item["name"].lower())
    return found

WEEKDAYS = ["Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom"]
WEEKDAYS_LONG = [
    "Segunda",
    "Terça",
    "Quarta",
    "Quinta",
    "Sexta",
    "Sábado",
    "Domingo",
]
MONTHS = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]


def _fmt_uptime(seconds):
    seconds = int(seconds)
    hours, rem = divmod(max(0, seconds), 3600)
    minutes = rem // 60
    if hours:
        return f"{hours}h {minutes:02d}min"
    return f"{minutes}min"


class Bridge(QObject):
    statsChanged = Signal()
    clockChanged = Signal()
    networksChanged = Signal()
    filesChanged = Signal()
    terminalChanged = Signal()
    notesChanged = Signal()
    sessionsChanged = Signal()
    launcherChanged = Signal()
    notificationsChanged = Signal()
    storeChanged = Signal()
    cloudChanged = Signal()
    systemChanged = Signal()
    updateChanged = Signal()
    uiUpdateChanged = Signal()
    updateActionRequested = Signal(str, str)
    storeDataChanged = Signal(str, str)
    toastRequested = Signal(str)
    lockRequested = Signal()
    featuresChanged = Signal()
    penBackRequested = Signal()
    appDataChanged = Signal(str)
    appDataRefresh = Signal()
    themePaletteRequested = Signal(int)

    def __init__(self, config=None, parent=None):
        super().__init__(parent)
        self.cfg = config or Config()
        self._feature_flags = load_feature_flags(self.cfg)
        self._active_app = ""
        self._safe_mode = bool(
            self._feature("enableSafeMode") and safe_mode_service.is_active(self.cfg)
        )
        self._updater = UpdateManager(self.cfg)
        self._ui_updater = UiUpdateManager(self.cfg)
        self.net = NetworkService(self.cfg)
        self.share = ShareServer()
        self.notes_store = NotesStore(DATA_DIR / "notes.json")
        self.store = StoreService(self.cfg)
        self.cloud = CloudService(self.cfg)
        self.vault = Vault()
        self._apps = list(APPS)
        self._app_ram = dict(APP_RAM)
        self._busy = {"store": "", "cloud": "", "fetch": "", "wifi": "", "updates": ""}
        self._auto_backup_pending = False
        self._rate_limiter = RateLimiter()
        self._vault_unlocked_at = 0.0
        self._store_progress = 0
        self._store_message = self.store.message
        self._cloud_status = {"ok": False, "last": "", "bytes": 0, "auto": self.cloud.auto, "error": ""}
        self._workers = []
        self._reload_catalog()

        self._external_apps = (
            [] if self._safe_mode or not self._feature("enableExternalApps")
            else _scan_desktop_apps()
        )
        self._audio_output = str(self.cfg.get("audio_output", AUDIO_OUTPUTS[0]))
        if self._audio_output not in AUDIO_OUTPUTS:
            self._audio_output = AUDIO_OUTPUTS[0]
        self._bt_devices = self.net.bluetooth_devices()
        self._ext_seen = None
        self._temp_alert = 0.0
        self._sd_history = [0.0] * 48
        self._usb_history = [0.0] * 48

        mode = self.cfg.get("lock_mode")
        self._lock_mode = mode if mode in ("pin", "password") else "pin"
        self._lock_enabled = bool(
            self.cfg.get("lock_enabled", self.cfg.get("pin_enabled", False))
        )
        self._lock_hash = str(self.cfg.get("lock_hash") or "")
        if not self._lock_hash:
            legacy = str(self.cfg.get("pin", "") or "")
            if legacy:
                self._lock_hash = hash_secret(legacy)
                self._lock_mode = "pin"
                self.cfg.set("lock_hash", self._lock_hash)
                self.cfg.set("lock_mode", "pin")
        if "pin" in self.cfg.data or "pin_enabled" in self.cfg.data:
            self.cfg.data.pop("pin", None)
            self.cfg.data.pop("pin_enabled", None)
            self.cfg.save()

        self._cpu = 14.0
        self._temp = 48.0
        self._ram_pct = 32.0
        self._ram_text = "310 / 1024 MB"
        self._storages = []
        self._ext_present = False
        self._uptime = 0
        self._battery = 87
        self._charging = True
        self._cpu_history = [12.0] * 48
        self._temp_history = [46.0] * 48
        self._ram_history = [30.0] * 48

        self._wifi = bool(self.cfg.get("wifi", True))
        self._bt = bool(self.cfg.get("bt", False))
        self._ssh = bool(self.cfg.get("ssh", False))
        self._hotspot = bool(self.cfg.get("hotspot", False))
        self._http = self.share.running
        self._eco = bool(self.cfg.get("eco", False))
        self._brightness = int(self.cfg.get("brightness", 88))

        # Feature services (items 7-35).  All of them keep their own state on
        # disk under data/ and never block the QML thread at construction.
        self.display_service = DisplayService(self.cfg, self._brightness)
        self._brightness = self.display_service.value
        self.calibration = CalibrationService(config=self.cfg)
        self.selftest = HardwareSelfTest()
        self.search = SearchService(self.cfg, self._apps, self.notes_store.all())
        self.widgets = WidgetService(self.cfg)
        self.widgets.enabled = self._feature("enableWidgets")
        self.notification_service = NotificationService()
        self._notifications = self.notification_service.all()
        self._notif_seq = self.notification_service.seq
        self._update_notification_ids = set()
        self.trash = TrashService()
        self.pen = PenService(self.cfg)
        self.keyboard = KeyboardService(self.cfg)
        self.recovery = RecoveryService(self.vault)
        self.totp = TotpService(self.vault)
        self.automation = AutomationService()
        self.alerts = AlertService()
        self.power = PowerService(self.cfg)
        self.log_service = LogService()
        self.release_notes = ReleaseNotesService()
        self.release_notes.load()

        # Selected hosted-app features and Settings additions.  Construction is
        # local and bounded; no service contacts the network until asked.
        self.app_features = AppFeatureHub()
        self.display_firmware = DisplayFirmwareService()
        self.font_service = FontService(self.cfg)
        self.auto_theme = AutoThemeService()
        self._auto_theme_palette = self.auto_theme.apply()
        if self._auto_theme_palette is not None:
            self.cfg.set("theme", self._auto_theme_palette)

        self._fullscreen_app = ""
        self._fullscreen_shortcut = (
            "duplo toque na barra de status / swipe duplo do topo"
        )

        try:
            self._volume = max(0, min(100, int(self.cfg.get("volume", 70))))
        except Exception:
            self._volume = 70

        self._wifi_networks = []

        home = pathlib.Path.home()
        default_path = APP_DIR if os.name == "nt" else home
        if not default_path.exists():
            default_path = pathlib.Path("/")
        self._current_path = str(default_path)
        self._files = list_dir(self._current_path)

        self._terminal_log = (
            "ArchyOS Terminal · aarch64\n"
            "Digite um comando e toque em executar.\n\n"
        )
        self._terminal_busy = False
        self._runner = None

        self._sessions = []
        # Home layout is user state, not factory state: load it from config.
        self._load_home_layout()

        self._notifications = []
        self._notif_seq = 1
        self._notify("Archy OS", "Sistema iniciado · tema Archy", "power")
        self._notify(
            "Rede",
            f"Conectado a {self.net.ssid} · {self.net.local_ip()}",
            "wifi",
        )

        self._monitor = SystemMonitor(self)
        self._monitor.sampled.connect(self._on_sample)
        self._monitor.set_interval(2.0 if self._eco else 1.0)
        self._monitor.start()

        self._clock_timer = QTimer(self)
        self._clock_timer.timeout.connect(self._tick)
        self._clock_timer.start(1000)
        self._tick()

        self._cloud_timer = QTimer(self)
        self._cloud_timer.timeout.connect(self._check_auto_backup)
        self._cloud_timer.start(10 * 60 * 1000)
        QTimer.singleShot(15000, self._check_auto_backup)

        # The unified updater checks both channels quietly in the background.
        # Nothing is ever downloaded or applied here.
        self._update_timer = QTimer(self)
        self._update_timer.timeout.connect(self._background_update_check)
        self._update_timer.start(10 * 60 * 1000)
        QTimer.singleShot(30000, self._background_update_check)

        self.scanWifi()

    # ------------------------------------------------------------------
    # helpers
    def _valid_app(self, app_id):
        return valid_app_id(app_id) and any(a["id"] == app_id for a in self._apps)

    def _known_app(self, app_id):
        """Anything the launcher can show: native, Store package or Arch .desktop."""
        if self._valid_app(app_id):
            return True
        app_id = str(app_id)
        return app_id.startswith("ext:") and any(
            item["id"] == app_id for item in getattr(self, "_external_apps", [])
        )

    def _pinnable(self, app_id):
        """Known app, or an id already on the Home/Dock so it can be removed."""
        app_id = str(app_id)
        return (
            app_id in getattr(self, "_pinned", [])
            or app_id in getattr(self, "_dock", [])
            or self._known_app(app_id)
        )

    def _prune_external_pins(self):
        """Forget pins whose .desktop app disappeared; never leave a list empty."""
        def alive(app_id):
            return not str(app_id).startswith("ext:") or self._known_app(app_id)

        pinned = [item for item in self._pinned if alive(item)]
        dock = [item for item in self._dock if alive(item)]
        if pinned == self._pinned and dock == self._dock:
            return
        self._pinned = pinned or list(FACTORY_PINNED)
        self._dock = dock or list(FACTORY_DOCK)
        self.cfg.set("pinned", self._pinned)
        self.cfg.set("dock", self._dock)
        self.launcherChanged.emit()

    def _feature(self, name):
        return feature_flags.enabled(name, self._feature_flags)

    def _permitted(self, capability):
        """Check the capability of the app currently in focus."""
        return app_permissions.check(
            self._active_app, capability, APPS_ROOT, self.store.apps
        )

    def _denied(self, capability):
        self.toastRequested.emit("Permissão negada")
        self._notify(
            "Permissão negada",
            f"{self._active_app or 'app'} não possui {capability}",
            "lock",
            self._active_app,
        )
        return False

    def _guard(self, capability):
        if self._permitted(capability):
            return True
        return self._denied(capability)

    def _refresh_safe_mode(self):
        self._safe_mode = bool(
            self._feature("enableSafeMode") and safe_mode_service.is_active(self.cfg)
        )
        if self._safe_mode or not self._feature("enableExternalApps"):
            self._external_apps = []
        else:
            self._external_apps = _scan_desktop_apps()
        self._prune_external_pins()
        self._reload_catalog()
        self.systemChanged.emit()

    def _load_home_layout(self):
        """Load pinned/dock from config, filtering unknown or stale app ids."""
        def clean(value, fallback, limit):
            if isinstance(value, list):
                result = [str(item) for item in value if self._known_app(item)]
                result = list(dict.fromkeys(result))[:limit]
                if result:
                    return result
            return list(fallback)

        self._pinned = clean(self.cfg.get("pinned"), FACTORY_PINNED, 12)
        self._dock = clean(self.cfg.get("dock"), FACTORY_DOCK, 5)
        self.cfg.set("pinned", self._pinned)
        self.cfg.set("dock", self._dock)

    def _reload_catalog(self):
        """Built-in apps first, then installed Store packages."""
        apps = list(APPS)
        for meta in self.store.apps:
            app_id = meta.get("id", "")
            if not valid_app_id(app_id) or app_id in BUILTIN_IDS:
                continue
            if self._safe_mode or not self.store.is_installed(app_id):
                continue
            tint = str(meta.get("tint", "#0A84FF"))
            if not re.fullmatch(r"#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?", tint):
                tint = "#0A84FF"
            icon = str(meta.get("icon", "grid"))
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}", icon):
                icon = "grid"
            try:
                ram = max(1, min(512, int(meta.get("ram", 12))))
            except (TypeError, ValueError):
                ram = 12
            apps.append(
                {
                    "id": app_id,
                    "name": str(meta.get("name", app_id))[:60],
                    "icon": icon,
                    "tint": tint,
                    "ram": ram,
                    "source": self.store.source(app_id),
                    "store": True,
                }
            )
        self._apps = apps
        self._app_ram = {app["id"]: app["ram"] for app in apps}
        self.launcherChanged.emit()
        self.storeChanged.emit()

    def _start_worker(self, action, app_id="", quiet=False):
        queue = _queue_for_action(action)
        if self._busy[queue]:
            if not quiet:
                self.toastRequested.emit("Aguarde a operação atual")
            return False
        if action in ("install", "uninstall", "fetch") and not valid_app_id(app_id):
            self.toastRequested.emit("App invalido")
            return
        self._busy[queue] = action
        if action == "wifiscan":
            self.net.scanning = True
            self.networksChanged.emit()
        else:
            self._store_progress = 0
            self._store_message = "Conectando à VPS…" if queue in ("store", "cloud") else "Carregando dados…"
        self.storeChanged.emit()
        self.cloudChanged.emit()

        worker = BridgeWorker(self, action, app_id)
        thread = QThread(self)
        worker.moveToThread(thread)
        thread.started.connect(worker.run)
        worker.progress.connect(self._on_worker_progress)
        worker.dataReady.connect(self.storeDataChanged)
        worker.wifiReady.connect(self._on_wifi_scan)
        worker.finished.connect(lambda done, text, w=worker: self._on_worker_finished(done, text, w))
        worker.updateResult.connect(self._on_update_worker_result)
        worker.finished.connect(thread.quit)
        worker.finished.connect(worker.deleteLater)
        thread.finished.connect(thread.deleteLater)
        self._workers.append((thread, worker))
        thread.start()
        return True

    def _on_worker_progress(self, value, text):
        self._store_progress = int(value)
        self._store_message = str(text)
        self.storeChanged.emit()

    def _on_wifi_scan(self, networks):
        self._wifi_networks = list(networks)[:50]
        self.net.scanning = False
        self.networksChanged.emit()

    def _on_worker_finished(self, ok, message, worker=None):
        action = getattr(worker, "action", "")
        queue = _queue_for_action(action) if action else ""
        if queue:
            self._busy[queue] = ""
        self._workers = [
            entry for entry in self._workers if entry[1] is not worker
        ]
        self._store_message = str(message)
        self._store_progress = 100 if ok else 0
        if action in ("refresh", "install", "uninstall"):
            self._reload_catalog()
        if action == "backup" and self._auto_backup_pending:
            # Only stamp the day after the transfer really succeeded.
            if ok:
                self.cfg.set("cloud_auto_day", time.strftime("%Y-%m-%d"))
            self._auto_backup_pending = False
        if action == "wifiscan":
            self.net.scanning = False
            self.networksChanged.emit()
        self.storeChanged.emit()
        self.cloudChanged.emit()
        self.launcherChanged.emit()
        if message:
            self.toastRequested.emit(str(message)[:110])

    @Slot(bool, str)
    def _on_update_worker_result(self, found, action):
        self.uiUpdateChanged.emit()
        self.updateChanged.emit()
        if action == "check":
            if found:
                self._notify(
                    "ArchyOS Update",
                    "Nova versão disponível. Abra Configurações para baixar.",
                    "refresh", app="settings",
                )
            else:
                self.toastRequested.emit("Nenhuma atualização disponível")
            return
        if action == "checkquiet":
            return
        if action == "download":
            if not found:
                self.toastRequested.emit("Nada para baixar")
                return
            self._notify(
                "ArchyOS Update",
                "Atualização baixada e verificada. Deseja aplicar agora?",
                "refresh",
                app="settings",
                actions=[
                    {"id": "applyUpdate", "target": ""},
                    {"id": "dismiss", "target": ""},
                ],
            )
            notification = next(
                (item for item in self.notification_service.all()
                 if item["title"] == "ArchyOS Update"), None
            )
            if notification:
                self._update_notification_ids.add(notification["id"])

    def _notify(self, title, body, icon, app="", actions=None):
        payload = {
            "id": str(self._notif_seq),
            "title": title,
            "body": body,
            "icon": icon,
            "app": app,
            "time": time.strftime("%H:%M"),
        }
        if actions:
            payload["actions"] = actions
        entry = self.notification_service.post(payload)
        self._notif_seq = self.notification_service.seq
        if entry is not None:
            self._notifications = self.notification_service.all()
        self.log_service.record(f"{title}: {body}", "info", app or "sys")
        self.notificationsChanged.emit()

    def _log(self, message, level="info", app="sys"):
        self.log_service.record(message, level, app)
        self.featuresChanged.emit()

    def _cloud_age_hours(self):
        created = str((self.cloud.last or {}).get("created", ""))
        try:
            stamp = time.mktime(time.strptime(created, "%Y-%m-%d %H:%M:%S"))
            return max(0.0, (time.time() - stamp) / 3600.0)
        except (ValueError, TypeError):
            return 9999.0

    def _automation_snapshot(self):
        return {
            "cpu": self._cpu,
            "temp": self._temp,
            "ram": self._ram_pct,
            "ramText": self._ram_text,
            "battery": self._battery,
            "charging": self._charging,
            "disk": max((float(item.get("pct", 0)) for item in self._storages), default=0.0),
            "wifiOn": self._wifi,
            "ssid": self.net.ssid,
            "clock": self._clock,
            "cloudAgeHours": self._cloud_age_hours(),
        }

    def _execute_action(self, action):
        """Run a trusted automation/notification action descriptor."""
        kind = str((action or {}).get("type", action.get("action", "")) if action else "")
        value = str((action or {}).get("value", action.get("target", "")) if action else "")
        if kind == "notify":
            self._notify("Automação", value or "Ação executada", "notification")
        elif kind == "profile":
            self.setPowerProfile(value)
        elif kind in ("open", "openApp", "focus"):
            if self._valid_app(value):
                self.openApp(value)
            elif value:
                self.openFolder(value)
        elif kind == "closeApp":
            self.closeApp(value)
        elif kind in ("sync", "backup"):
            if self._feature("enableCloud") and self._guard("cloud"):
                self._start_worker("backup")
        elif kind == "scan":
            if self._guard("network"):
                self.scanWifi()
        elif kind == "clear":
            self.clearNotifications()
        elif kind == "settings":
            self.openApp("settings")
        else:
            return False
        self._log(f"Ação executada: {kind}", "debug", "automation")
        return True

    def _run_automation_actions(self, actions):
        for action in actions or []:
            self._execute_action(action)

    def _on_sample(self, data):
        self._cpu = data.get("cpu", self._cpu)
        self._temp = data.get("temp", self._temp)
        self._ram_pct = data.get("ramPct", self._ram_pct)
        self._ram_text = data.get("ramText", self._ram_text)
        self._storages = data.get("storages", self._storages)
        self._ext_present = bool(data.get("extPresent", False))
        self._uptime = data.get("uptime", self._uptime)
        self._battery = data.get("battery", self._battery)
        self._charging = bool(data.get("charging", True))

        # Session RAM is presentation-only jitter; keep it on the sampling
        # thread and freeze it (rather than stopping updates) in eco mode.
        for session in self._sessions:
            base = int(self._app_ram.get(session["id"], 10))
            session["ram"] = max(4, base) if self._eco else max(
                4, int(base + random.uniform(-2.0, 3.0))
            )
        self.sessionsChanged.emit()

        self._cpu_history = (self._cpu_history + [round(self._cpu, 1)])[-48:]
        self._temp_history = (self._temp_history + [round(self._temp, 1)])[-48:]
        self._ram_history = (self._ram_history + [round(self._ram_pct, 1)])[-48:]

        sd_pct = 0.0
        usb_pct = 0.0
        for storage in self._storages:
            if str(storage.get("name", "")).startswith("USB"):
                usb_pct = float(storage.get("pct", 0.0))
            else:
                sd_pct = float(storage.get("pct", 0.0))
        self._sd_history = (self._sd_history + [round(sd_pct, 1)])[-48:]
        self._usb_history = (self._usb_history + [round(usb_pct, 1)])[-48:]
        self._watch_hardware()

        snapshot = self._automation_snapshot()
        if self._feature("enableAlerts"):
            for notice in self.alerts.evaluate(snapshot):
                self._notify(
                    notice["title"], notice["body"], notice["icon"],
                    notice["app"], notice.get("actions", []),
                )
        if self._feature("enableAutomations"):
            self._run_automation_actions(self.automation.evaluate(snapshot))
        self.featuresChanged.emit()
        self.statsChanged.emit()

    def _watch_hardware(self):
        """Raise real system notifications for hardware events."""
        if self._ext_seen is None:
            self._ext_seen = self._ext_present
        elif self._ext_present != self._ext_seen:
            usb = next(
                (s for s in self._storages if str(s.get("name", "")).startswith("USB")),
                None,
            )
            if self._ext_present and usb:
                self._notify(
                    "Dispositivo USB conectado",
                    f"{usb['name']} · {usb['text']} · {usb['mount']}",
                    "usb",
                    "files",
                )
            else:
                self._notify(
                    "Dispositivo USB removido",
                    "Armazenamento externo desmontado com segurança",
                    "usb",
                    "files",
                )
            self._ext_seen = self._ext_present

        if self._temp >= 75.0 and time.time() - self._temp_alert > 300:
            self._temp_alert = time.time()
            self._notify(
                "Temperatura elevada",
                f"SoC em {self._temp:.1f}°C · verifique a ventilação do Pi",
                "thermometer",
                "monitor",
            )

    def _tick(self):
        now = time.localtime()
        self._clock = time.strftime("%H:%M", now)
        self._seconds = now.tm_sec
        weekday = WEEKDAYS[now.tm_wday]
        self._date_short = f"{weekday}, {now.tm_mday:02d} {MONTHS[now.tm_mon - 1]}"
        self._date_long = (
            f"{WEEKDAYS_LONG[now.tm_wday]}, {now.tm_mday} de "
            f"{MONTHS[now.tm_mon - 1]} de {now.tm_year}"
        )
        self._greeting = (
            "Bom dia"
            if 5 <= now.tm_hour < 12
            else "Boa tarde"
            if 12 <= now.tm_hour < 18
            else "Boa noite"
        )

        # Simulated aria2 queues advance here so the UI never has to poll.
        if self.app_features.advance():
            self.appDataChanged.emit("*")

        palette = self.auto_theme.apply()
        if palette is not None and palette != self._auto_theme_palette:
            self._auto_theme_palette = palette
            self.cfg.set("theme", palette)
            self.themePaletteRequested.emit(palette)
            self.systemChanged.emit()

        self.statsChanged.emit()
        self.clockChanged.emit()

    # ------------------------------------------------------------------
    # clock / identity
    @Property(str, notify=clockChanged)
    def clock(self):
        return self._clock

    @Property(int, notify=clockChanged)
    def seconds(self):
        return self._seconds

    @Property(str, notify=clockChanged)
    def dateStr(self):
        return self._date_short

    @Property(str, notify=clockChanged)
    def longDate(self):
        return self._date_long

    @Property(str, notify=clockChanged)
    def greeting(self):
        return self._greeting

    @Property(str, constant=True)
    def hostname(self):
        try:
            return platform.node() or "archyos"
        except Exception:
            return "archyos"

    @Property(str, constant=True)
    def model(self):
        if os.name != "nt":
            for candidate in (
                "/proc/device-tree/model",
                "/sys/firmware/devicetree/base/model",
            ):
                try:
                    with open(candidate, "r", encoding="utf-8", errors="replace") as handle:
                        text = handle.read().replace("\x00", "").strip()
                        if text:
                            return text
                except Exception:
                    continue
        return "Raspberry Pi 3 Model B Plus"

    @Property(str, constant=True)
    def osVersion(self):
        return "ArchyOS 1.3.0 · Expressive"

    @Property(str, constant=True)
    def kernel(self):
        if os.name == "nt":
            return "6.6.31-aarch64 (simulado)"
        try:
            return f"{platform.release()} {platform.machine()}"
        except Exception:
            return "Linux aarch64"

    @Property(str, constant=True)
    def simulator(self):
        return os.name == "nt"

    # ------------------------------------------------------------------
    # manifest, permissions, flags, safe mode and onboarding
    @Property(int, notify=systemChanged)
    def manifestVersion(self):
        return MANIFEST_VERSION

    @Slot(str, result="QVariant")
    def appManifest(self, app_id):
        """Installed v2 manifest merged with the validated catalog metadata."""
        app_id = str(app_id or "")
        installed, ok, catalog = None, False, None
        if valid_app_id(app_id):
            installed, ok = read_json(APPS_ROOT / app_id / "manifest.json", None)
            catalog = self.store.meta(app_id)
        return merge_manifest(
            installed if ok and isinstance(installed, dict) else {},
            catalog or {},
            app_id,
            str(self.store._versions.get(app_id, "")),
        )

    @Slot(str, str, result=bool)
    def appPermission(self, app_id, capability):
        return app_permissions.check(
            app_id, capability, APPS_ROOT, self.store.apps
        )

    @Property(str, notify=systemChanged)
    def activeApp(self):
        return self._active_app

    @Slot(str, result=bool)
    def featureEnabled(self, name):
        return self._feature(name)

    @Slot(str, bool, result=bool)
    def setFeatureFlag(self, name, enabled):
        if not feature_flags.set_flag(self.cfg, name, enabled):
            return False
        self._feature_flags = load_feature_flags(self.cfg)
        self._refresh_safe_mode()
        self.toastRequested.emit(f"Recurso {name}: {'ativado' if enabled else 'desativado'}")
        return True

    @Property(bool, notify=systemChanged)
    def onboardingComplete(self):
        if not self._feature("enableOnboarding"):
            return True
        return onboarding_service.is_complete(self.cfg)

    def _onboarding_pin(self, pin):
        return self.setCredential("pin", pin)

    def _onboarding_wifi(self, ssid, password):
        ok, message = self.net.connect(ssid, password)
        self.statsChanged.emit()
        self.toastRequested.emit(message[:110])
        return ok, message

    def _onboarding_cloud(self):
        if not self._feature("enableCloud"):
            return True
        if any(self._busy.values()):
            return False
        self._start_worker("backup")
        return True

    @Slot(str, result=bool)
    def completeOnboarding(self, configJson):
        if not self._guard("settings"):
            return False
        payload, errors = onboarding_service.normalize(configJson)
        if errors:
            self.toastRequested.emit(errors[0][:110])
            return False
        results = onboarding_service.apply(
            self.cfg,
            payload,
            connect_wifi=self._onboarding_wifi,
            apply_pin=self._onboarding_pin,
            set_timezone=onboarding_service.set_timezone,
            set_hostname=onboarding_service.set_device_name,
            cloud_backup=self._onboarding_cloud,
        )
        self.statsChanged.emit()
        self.systemChanged.emit()
        failed = [name for name, ok in results.items() if not ok]
        self.toastRequested.emit(
            "Configuração inicial concluída"
            if not failed
            else "Configuração salva com avisos: " + ", ".join(failed)[:80]
        )
        return True

    @Property(bool, notify=systemChanged)
    def safeMode(self):
        return bool(self._safe_mode)

    @Slot(result=bool)
    def rebootSafeMode(self):
        if not self._guard("system"):
            return False
        if not self._feature("enableSafeMode"):
            self.toastRequested.emit("Modo seguro desativado")
            return False
        safe_mode_service.enable(self.cfg)
        self._refresh_safe_mode()
        if os.name == "nt":
            self.toastRequested.emit("Modo seguro ativado · reinício simulado")
        else:
            ok, detail = safe_mode_service.reboot()
            self.toastRequested.emit(
                "Reiniciando em modo seguro" if ok else f"Reinicio indisponível: {detail[:70]}"
            )
        return True

    # ------------------------------------------------------------------
    # A/B system updates
    @Property(str, notify=updateChanged)
    def updateState(self):
        return self._updater.state

    @Property("QVariant", notify=updateChanged)
    def updateInfo(self):
        return dict(self._updater.info)

    @Property("QVariant", notify=updateChanged)
    def updateSlots(self):
        return self._updater.slots()

    @Slot(result=bool)
    def checkSystemUpdate(self):
        """Let the single ArchyOS Update button discover a newer system image."""
        if not self._guard("system") or not self._feature("enableStoreUpdates"):
            return False
        ok = self._updater.check()
        self.updateChanged.emit()
        if ok:
            self.toastRequested.emit(
                "Atualização do sistema disponível: %s" % self._updater.info.get("version", "")
            )
        elif self._updater.error:
            self.toastRequested.emit("Falha: %s" % self._updater.error[:90])
        return ok

    @Property(str, notify=updateChanged)
    def updateCurrentSlot(self):
        return str(self._updater.slots().get("current", ""))

    @Property(str, notify=updateChanged)
    def updatePreviousSlot(self):
        return str(self._updater.slots().get("previous", ""))

    @Slot(str, result=bool)
    def prepareSystemUpdate(self, manifestJson):
        if not self._guard("system") or not self._feature("enableStoreUpdates"):
            return False
        ok = self._updater.prepare(manifestJson)
        self.updateChanged.emit()
        self.toastRequested.emit(
            "Atualização preparada" if ok else f"Falha: {self._updater.error[:90]}"
        )
        return ok

    @Slot(result=bool)
    def applySystemUpdate(self):
        if not self._guard("system") or not self._feature("enableStoreUpdates"):
            return False
        ok = self._updater.apply()
        self.updateChanged.emit()
        self.toastRequested.emit(
            "Atualização aplicada" if ok else f"Falha: {self._updater.error[:90]}"
        )
        return ok

    @Slot(result=bool)
    def rollbackSystemUpdate(self):
        if not self._guard("system") or not self._feature("enableStoreUpdates"):
            return False
        ok = self._updater.rollback()
        self.updateChanged.emit()
        self.toastRequested.emit(
            "Revertido para o slot anterior" if ok else f"Falha: {self._updater.error[:90]}"
        )
        return ok

    # ------------------------------------------------------------------
    # lightweight UI/config update channel (separate from full-image updates)
    def _ui_update_allowed(self):
        if not self._feature("enableUiUpdates"):
            self._ui_updater.error = "Canal de atualização de UI desativado"
            self.uiUpdateChanged.emit()
            self.toastRequested.emit(self._ui_updater.error[:110])
            return False
        return self._guard("system")

    def _finish_ui_update(self, ok, success_message):
        self.uiUpdateChanged.emit()
        error = self._ui_updater.error
        if error:
            self.toastRequested.emit(f"Falha: {error[:90]}")
        elif ok and success_message:
            self.toastRequested.emit(success_message)
        return ok

    @Property(str, notify=uiUpdateChanged)
    def uiUpdateState(self):
        return self._ui_updater.state

    @Property("QVariant", notify=uiUpdateChanged)
    def uiUpdateInfo(self):
        return dict(self._ui_updater.info)

    @Property(bool, notify=uiUpdateChanged)
    def uiUpdateAvailable(self):
        return bool(self._ui_updater.available)

    @Property("QVariant", notify=uiUpdateChanged)
    def uiUpdateSlots(self):
        return self._ui_updater.slots()

    @Property(str, notify=uiUpdateChanged)
    def uiUpdateError(self):
        return self._ui_updater.error

    @Slot(result=bool)
    def checkUiUpdate(self):
        if not self._ui_update_allowed():
            return False
        ok = self._ui_updater.check()
        return self._finish_ui_update(
            ok, f"Atualização de UI disponível: {self._ui_updater.info.get('version', '')}"
        )

    @Slot(str, result=bool)
    def prepareUiUpdate(self, manifestJson):
        if not self._ui_update_allowed():
            return False
        ok = self._ui_updater.prepare(manifestJson)
        return self._finish_ui_update(ok, "Atualização de UI preparada")

    @Slot(result=bool)
    def applyUiUpdate(self):
        if not self._ui_update_allowed():
            return False
        ok = self._ui_updater.apply()
        return self._finish_ui_update(ok, "Atualização de UI aplicada")

    @Slot(result=bool)
    def rollbackUiUpdate(self):
        if not self._ui_update_allowed():
            return False
        ok = self._ui_updater.rollback()
        return self._finish_ui_update(ok, "UI revertida para o slot anterior")

    # ------------------------------------------------------------------
    # one unified ArchyOS Update flow (UI + System)
    def _background_update_check(self):
        """Silent periodic check on a worker thread; never downloads or applies."""
        self._start_worker("updatecheckquiet", quiet=True)

    def _check_all_updates_sync(self, quiet=False):
        """Worker-side check of both channels.  Never writes a payload."""
        found = False
        if self._feature("enableUiUpdates"):
            self._ui_updater.check()
            found = found or bool(self._ui_updater.available)
        if self._feature("enableStoreUpdates"):
            self._updater.check()
            found = found or bool(self._updater.available)
        return found

    def _download_all_updates_sync(self):
        """Worker-side download of whatever was discovered by the check."""
        downloaded = False
        if (
            self._feature("enableUiUpdates")
            and self._ui_updater.available
            and self._ui_updater.state != "ready"
        ):
            downloaded = self._ui_updater.prepare_available() or downloaded
        if (
            self._feature("enableStoreUpdates")
            and self._updater.available
            and self._updater.state != "ready"
        ):
            downloaded = self._updater.prepare_available() or downloaded
        return downloaded

    @Slot(result=bool)
    def checkAllUpdates(self):
        """Start a non-blocking ArchyOS UI + System check."""
        if self._busy.get("updates"):
            self.toastRequested.emit("Aguarde a verificação atual")
            return False
        self._start_worker("updatecheck")
        return True

    @Slot(result=bool)
    def downloadAllUpdates(self):
        """Download discovered updates off the UI thread; apply only on notice."""
        if self._busy.get("updates"):
            self.toastRequested.emit("Aguarde a operação de atualização atual")
            return False
        self._start_worker("updatedownload")
        return True

    @Slot(result=bool)
    def notifyPendingUpdates(self):
        """Re-post the apply prompt after the notification was dismissed."""
        if self._ui_updater.state != "ready" and self._updater.state != "ready":
            return False
        self._on_update_worker_result(True, "download")
        return True

    @Slot(result=bool)
    def discardPendingUpdates(self):
        """Throw away everything staged by downloadAllUpdates, without applying."""
        ok = True
        try:
            ok = self._ui_updater.discard() and ok
        except Exception:
            ok = False
        try:
            ok = self._updater.discard() and ok
        except Exception:
            ok = False
        for notif_id in list(self._update_notification_ids):
            self.dismissNotification(notif_id)
        self._update_notification_ids.clear()
        self.uiUpdateChanged.emit()
        self.updateChanged.emit()
        self.toastRequested.emit(
            "Atualização descartada" if ok else "Não foi possível descartar a atualização"
        )
        return ok

    @Slot(result=bool)
    def applyPendingUpdates(self):
        """Apply everything staged by downloadAllUpdates, UI before System."""
        ok = True
        if self._ui_updater.state == "ready":
            ok = self.applyUiUpdate() and ok
        if self._updater.state == "ready":
            ok = self.applySystemUpdate() and ok
        for notif_id in list(self._update_notification_ids):
            self.dismissNotification(notif_id)
        self._update_notification_ids.clear()
        return ok

    @Property(int, notify=statsChanged)
    def cores(self):
        try:
            return os.cpu_count() or 4
        except Exception:
            return 4

    # ------------------------------------------------------------------
    # live metrics
    @Property(float, notify=statsChanged)
    def cpu(self):
        return self._cpu

    @Property(float, notify=statsChanged)
    def temp(self):
        return self._temp

    @Property(float, notify=statsChanged)
    def ramPct(self):
        return self._ram_pct

    @Property(str, notify=statsChanged)
    def ramText(self):
        return self._ram_text

    @Property(str, notify=statsChanged)
    def uptimeText(self):
        return _fmt_uptime(self._uptime)

    @Property("QVariantList", notify=statsChanged)
    def cpuHistory(self):
        return self._cpu_history

    @Property("QVariantList", notify=statsChanged)
    def tempHistory(self):
        return self._temp_history

    @Property("QVariantList", notify=statsChanged)
    def ramHistory(self):
        return self._ram_history

    @Property("QVariantList", notify=statsChanged)
    def storages(self):
        return self._storages

    @Property("QVariantList", notify=statsChanged)
    def sdHistory(self):
        return self._sd_history

    @Property("QVariantList", notify=statsChanged)
    def usbHistory(self):
        return self._usb_history

    @Property(bool, notify=statsChanged)
    def extPresent(self):
        return self._ext_present

    @Property(int, notify=statsChanged)
    def battery(self):
        return self._battery

    @Property(bool, notify=statsChanged)
    def charging(self):
        return self._charging

    # ------------------------------------------------------------------
    # network identity
    @Property(str, notify=statsChanged)
    def ip(self):
        return self.net.local_ip()

    @Property(str, notify=statsChanged)
    def mac(self):
        return self.net.mac_address()

    @Property(str, notify=statsChanged)
    def ssid(self):
        return self.net.ssid

    # ------------------------------------------------------------------
    # toggles
    @Property(bool, notify=statsChanged)
    def wifiOn(self):
        return self._wifi

    @Property(bool, notify=statsChanged)
    def btOn(self):
        return self._bt

    @Property(bool, notify=statsChanged)
    def sshOn(self):
        return self._ssh

    @Property(bool, notify=statsChanged)
    def hotspotOn(self):
        return self._hotspot

    @Property(bool, notify=statsChanged)
    def httpShareOn(self):
        return self._http

    @Property(bool, notify=statsChanged)
    def ecoMode(self):
        return self._eco

    @Property(int, notify=statsChanged)
    def brightness(self):
        return self._brightness

    @Property(str, notify=statsChanged)
    def audioOutput(self):
        return self._audio_output

    @Property("QVariantList", constant=True)
    def audioOutputs(self):
        return list(AUDIO_OUTPUTS)

    @Slot(str)
    def setAudioOutput(self, label):
        if not self._guard("settings"):
            return
        label = str(label or "")
        if label not in AUDIO_OUTPUTS or label == self._audio_output:
            return
        ok, message = self.net.set_audio_output(label)
        if not ok:
            self.toastRequested.emit(message)
            return
        self._audio_output = label
        self.cfg.set("audio_output", label)
        if label == "Bluetooth" and not self._bt:
            self._bt = True
            self.net.set_bluetooth(True)
            self.cfg.set("bt", True)
        self.statsChanged.emit()
        self._notify("Saída de áudio", f"Roteando para {label}", "signal")
        self.toastRequested.emit(f"Saída: {label}")

    @Property("QVariantList", notify=statsChanged)
    def btDevices(self):
        return self._bt_devices

    @Property(str, notify=statsChanged)
    def btConnected(self):
        for device in self._bt_devices:
            if device.get("connected"):
                return str(device.get("name", ""))
        return ""

    @Slot()
    def scanBt(self):
        if not self._guard("network"):
            return
        self._bt_devices = self.net.bluetooth_devices()
        self.statsChanged.emit()
        self.toastRequested.emit("Procurando dispositivos Bluetooth…")

    @Slot(str)
    def pairBt(self, name):
        if not self._guard("network"):
            return
        if not self._bt:
            self.toastRequested.emit("Ative o Bluetooth para parear")
            return
        self.toastRequested.emit(f"Pareando {name}…")
        ok, message = self.net.pair_bluetooth(name)
        self._bt_devices = self.net.bluetooth_devices()
        if ok:
            self._audio_output = "Bluetooth"
            self.cfg.set("audio_output", "Bluetooth")
            self._notify(
                "Bluetooth",
                f"{name} pareado · áudio roteado para o dispositivo",
                "bluetooth",
            )
        self.statsChanged.emit()
        self.toastRequested.emit(f"{name} conectado" if ok else message[:80])

    @Slot(int, result=bool)
    def setBrightness(self, value):
        if not self._guard("settings"):
            return False
        ok = self.display_service.set(value)
        self._brightness = self.display_service.value
        self.statsChanged.emit()
        self.featuresChanged.emit()
        return ok

    @Property(int, notify=statsChanged)
    def volume(self):
        return self._volume

    @Property(str, notify=statsChanged)
    def volumeText(self):
        return f"{self._volume}%"

    @Slot(int)
    def setVolume(self, value):
        if not self._guard("settings"):
            return
        self._volume = max(0, min(100, int(value)))
        self.cfg.set("volume", self._volume, persist=False)
        if os.name != "nt":
            for argv in (
                ["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{self._volume}%"],
                ["amixer", "-q", "sset", "Master", f"{self._volume}%"],
            ):
                try:
                    result = subprocess.run(
                        argv, timeout=4, check=False,
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
                    if result.returncode == 0:
                        break
                except Exception:
                    continue
        self.statsChanged.emit()

    @Slot(str)
    def toggleFeature(self, name):
        name = (name or "").upper()
        cap = "network" if name in ("WIFI", "BT", "HOTSPOT", "SSH") else (
            "files" if name == "HTTP" else "settings"
        )
        if not self._guard(cap):
            return
        if name == "WIFI":
            self._wifi = not self._wifi
            self.net.set_wifi(self._wifi)
            self.cfg.set("wifi", self._wifi)
            self._notify("Wi-Fi", "Ativado" if self._wifi else "Desativado", "wifi")
        elif name == "BT":
            self._bt = not self._bt
            self.net.set_bluetooth(self._bt)
            self.cfg.set("bt", self._bt)
            self._notify("Bluetooth", "Ativado" if self._bt else "Desativado", "bluetooth")
        elif name == "HOTSPOT":
            self._hotspot = not self._hotspot
            self.net.set_hotspot(self._hotspot)
            self.cfg.set("hotspot", self._hotspot)
            self._notify(
                "Hotspot",
                "Ponto de acesso ArchyOS ativo" if self._hotspot else "Hotspot desligado",
                "wifi",
            )
        elif name == "SSH":
            self._ssh = not self._ssh
            self.net.set_ssh(self._ssh)
            self.cfg.set("ssh", self._ssh)
            self._notify(
                "Servidor SSH",
                f"{'Ativo' if self._ssh else 'Parado'} · ssh {self.hostname}@{self.ip}",
                "terminal",
            )
        elif name == "HTTP":
            if self._http:
                self.stopShare()
            else:
                self.shareFolder()
            return
        elif name == "ECO":
            if not self._feature("enableEcoMode"):
                self.toastRequested.emit("Modo economia desativado")
                return
            target = "normal" if self.power.profile == "eco" else "eco"
            self.setPowerProfile(target)
        self.statsChanged.emit()

    # ------------------------------------------------------------------
    # wifi app
    @Property("QVariantList", notify=networksChanged)
    def wifiNetworks(self):
        return self._wifi_networks

    @Property(bool, notify=networksChanged)
    def wifiScanning(self):
        return bool(self.net.scanning)

    @Slot()
    def scanWifi(self):
        """Scan on a worker so the QML thread never blocks on nmcli."""
        if not self._guard("network"):
            return
        self._start_worker("wifiscan")

    @Slot(str, str)
    def connectWifi(self, ssid, password):
        if not self._guard("network"):
            return
        ssid = str(ssid or "").strip()
        if not valid_ssid(ssid):
            self.toastRequested.emit("SSID invalido")
            return
        self.toastRequested.emit(f"Conectando a {ssid}…")
        ok, message = self.net.connect(ssid, password)
        self.scanWifi()
        self._notify("Wi-Fi", message[:120] or f"Rede {ssid}", "wifi")
        self.statsChanged.emit()
        self.toastRequested.emit(f"Conectado a {ssid}" if ok else "Falha ao conectar")

    # ------------------------------------------------------------------
    # files
    @Property("QVariantList", notify=filesChanged)
    def files(self):
        return self._files

    @Property(str, notify=filesChanged)
    def currentPath(self):
        return self._current_path

    @Property(str, notify=filesChanged)
    def parentPath(self):
        parent = os.path.dirname(os.path.normpath(self._current_path))
        return parent if parent and parent != self._current_path else ""

    @Property(str, notify=statsChanged)
    def shareUrl(self):
        if not self.share.running or not self.share.token:
            return ""
        return f"http://{self.net.local_ip()}:{self.share.port}/?t={self.share.token}"

    @Property(str, notify=statsChanged)
    def sharePath(self):
        return self.share.path or ""

    @Slot()
    def refreshFiles(self):
        try:
            root = ensure_allowed(self._current_path)
            if not root.is_dir():
                raise UnsafeInput("pasta indisponivel")
        except Exception:
            fallback = APP_DIR if os.name == "nt" else pathlib.Path.home()
            try:
                root = ensure_allowed(fallback)
            except UnsafeInput:
                root = ensure_allowed(APP_DIR)
        self._current_path = str(root)
        self._files = list_dir(self._current_path)
        self.filesChanged.emit()

    @Slot(str)
    def openFolder(self, path):
        try:
            target = ensure_allowed(path)
        except UnsafeInput:
            self.toastRequested.emit("Pasta fora das áreas permitidas")
            return
        if target.is_dir():
            self._current_path = str(target)
            self.refreshFiles()

    @Slot()
    def goUp(self):
        parent = self.parentPath
        if parent:
            self.openFolder(parent)

    @Slot(str)
    def makeDir(self, name):
        if not self._guard("files"):
            return
        try:
            make_dir(self._current_path, name)
            self.refreshFiles()
            self.toastRequested.emit("Pasta criada")
        except FileExistsError:
            self.toastRequested.emit("Já existe uma pasta com esse nome")
        except Exception as exc:
            self.toastRequested.emit(f"Erro: {exc}")

    @Slot(str, str)
    def renameEntry(self, path, new_name):
        if not self._guard("files"):
            return
        try:
            rename(path, new_name)
            self.refreshFiles()
            self.toastRequested.emit("Renomeado")
        except Exception as exc:
            self.toastRequested.emit(f"Erro: {exc}")

    @Slot(str, result=bool)
    def deleteEntry(self, path):
        """Move to the ArchyOS Trash; never delete a File app entry directly."""
        if not self._guard("files"):
            return False
        ok = self.trash.move(path)
        self.refreshFiles()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.trash.message or ("Item movido para a lixeira" if ok else "Erro ao mover"))
        self._log(self.trash.message or "Falha na lixeira", "info" if ok else "warn", "files")
        return ok

    @Slot(str, result=str)
    def readFile(self, path):
        if not self._guard("files"):
            return ""
        return read_text(path)

    @Slot()
    def shareFolder(self):
        if not self._guard("files"):
            return
        ok, info = self.share.start(self._current_path)
        self._http = ok
        self.statsChanged.emit()
        if ok:
            self._notify(
                "Servidor HTTP",
                f"{self.shareUrl} · {os.path.basename(self._current_path) or '/'}",
                "share",
            )
            self.toastRequested.emit(f"Compartilhando em {self.shareUrl}")
        else:
            self.toastRequested.emit(f"Não foi possível iniciar: {info}")

    @Slot()
    def stopShare(self):
        if not self._guard("files"):
            return
        if self.share.running:
            self.share.stop()
        self._http = False
        self.statsChanged.emit()
        self._notify("Servidor HTTP", "Compartilhamento encerrado", "share")
        self.toastRequested.emit("Servidor HTTP parado")

    @Slot(result="QVariantList")
    def wallpaperImages(self):
        found = []
        dirs = [DATA_DIR / "wallpapers", APP_DIR / "assets" / "wallpapers"]
        if os.name != "nt":
            dirs.append(pathlib.Path.home() / "Pictures")
        for folder in dirs:
            try:
                for item in sorted(folder.iterdir()):
                    if item.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp"):
                        found.append(item.as_uri())
                        if len(found) >= 12:
                            return found
            except Exception:
                continue
        return found

    # ------------------------------------------------------------------
    # terminal
    @Property(str, notify=terminalChanged)
    def terminalLog(self):
        return self._terminal_log

    @Property(bool, notify=terminalChanged)
    def terminalBusy(self):
        return self._terminal_busy

    @Property(str, notify=statsChanged)
    def terminalCwd(self):
        return str(APP_DIR)

    @Slot(str)
    def runCommand(self, command):
        if not self._guard("terminal"):
            return
        command = (command or "").strip()
        if not command or self._terminal_busy:
            return
        if command in ("clear", "cls"):
            self._terminal_log = ""
            self.terminalChanged.emit()
            return
        self._terminal_log += f"archy@pi:~$ {command}\n"
        self._trim_log()
        self._terminal_busy = True
        self.terminalChanged.emit()

        self._runner = CommandRunner(command, cwd=str(APP_DIR), timeout=20, parent=self)
        self._runner.resultReady.connect(self._on_command_done)
        self._runner.start()

    def _trim_log(self):
        if len(self._terminal_log) > 24000:
            self._terminal_log = "…\n" + self._terminal_log[-20000:]

    def _on_command_done(self, output):
        text = (output or "").rstrip()
        self._terminal_log += (text + "\n" if text else "")
        self._trim_log()
        self._terminal_busy = False
        self.terminalChanged.emit()
        self._runner = None

    @Slot()
    def clearTerminal(self):
        self._terminal_log = ""
        self.terminalChanged.emit()

    @Slot()
    def ctrlC(self):
        if self._runner is not None:
            self._runner.kill()
            self._terminal_log += "^C\n"
            self.terminalChanged.emit()

    # ------------------------------------------------------------------
    # notes
    @Property("QVariantList", notify=notesChanged)
    def notes(self):
        return self.notes_store.all()

    @Slot(int, result=int)
    def createNote(self, color):
        note_id = self.notes_store.add("", color)
        self.notesChanged.emit()
        self.search.invalidate()
        return note_id

    @Slot(int, str, int)
    def saveNote(self, note_id, body, color):
        if self.notes_store.update(note_id, body, color):
            self.notesChanged.emit()
            self.search.invalidate()

    @Slot(int)
    def deleteNote(self, note_id):
        if self.notes_store.delete(note_id):
            self.notesChanged.emit()
            self.toastRequested.emit("Nota excluída")

    @Slot(int, result="QVariantList")
    def noteHistory(self, note_id):
        """Up to ten previous versions of a note, newest first."""
        return self.notes_store.history_of(note_id)

    @Slot(int, int, result=bool)
    def restoreNoteVersion(self, note_id, index):
        ok = self.notes_store.restore_version(note_id, index)
        if ok:
            self.notesChanged.emit()
            self.search.invalidate()
            self.toastRequested.emit("Versão da nota restaurada")
            self._log(f"Nota {note_id} restaurada para versão {index}", "info", "notes")
        return ok

    # ------------------------------------------------------------------
    # sessions / multitasking
    @Property("QVariantList", notify=sessionsChanged)
    def sessions(self):
        return self._sessions

    @Property(int, notify=sessionsChanged)
    def sessionRam(self):
        return sum(int(s.get("ram", 0)) for s in self._sessions)

    @Slot(str)
    def openApp(self, app_id):
        meta = next((a for a in self._apps if a["id"] == app_id), None)
        if meta is None:
            return
        for index, session in enumerate(self._sessions):
            if session["id"] == app_id:
                self._sessions.pop(index)
                break
        self._sessions.insert(
            0,
            {
                "id": meta["id"],
                "name": meta["name"],
                "icon": meta["icon"],
                "tint": meta["tint"],
                "ram": self._app_ram.get(meta["id"], 12),
                "ts": int(time.time()),
            },
        )
        del self._sessions[6:]
        self._active_app = str(app_id)
        self.systemChanged.emit()
        self.sessionsChanged.emit()

    @Slot(str)
    def closeApp(self, app_id):
        self._sessions = [s for s in self._sessions if s["id"] != app_id]
        if str(app_id) == self._active_app:
            self._active_app = self._sessions[0]["id"] if self._sessions else ""
            self.systemChanged.emit()
        self.sessionsChanged.emit()

    # ------------------------------------------------------------------
    # notifications
    @Property("QVariantList", notify=notificationsChanged)
    def notifications(self):
        return self.notification_service.all()

    @Slot(str)
    def showToast(self, message):
        self.toastRequested.emit(str(message))

    @Slot()
    def closeAllApps(self):
        self._sessions = []
        self._active_app = ""
        self.systemChanged.emit()
        self.sessionsChanged.emit()

    @Slot(str, result=bool)
    def dismissNotification(self, notif_id):
        ok = self.notification_service.dismiss(notif_id)
        self._notifications = self.notification_service.all()
        self.notificationsChanged.emit()
        return ok

    @Slot(result=bool)
    def clearNotifications(self):
        ok = self.notification_service.clear()
        self._notifications = []
        self.notificationsChanged.emit()
        return ok

    @Slot("QVariant", result=bool)
    def postNotification(self, payload):
        """Queue a notification from an app; actions are allowlisted."""
        raw = payload if isinstance(payload, dict) else None
        if raw is None:
            try:
                raw = json.loads(str(payload or ""))
            except (ValueError, TypeError):
                raw = None
        if not isinstance(raw, dict):
            return False
        entry = self.notification_service.post(raw)
        if entry is None:
            return False
        self._notifications = self.notification_service.all()
        self._notif_seq = self.notification_service.seq
        self.log_service.record(
            f"Notificação: {entry['title']} · {entry['body']}", "info",
            entry.get("app") or "sys",
        )
        self.notificationsChanged.emit()
        return True

    @Slot(str, str, result=bool)
    def notificationAction(self, notif_id, action):
        descriptor = self.notification_service.action(notif_id, action)
        if descriptor is None:
            return False
        if descriptor["action"] == "applyUpdate":
            # Only the notification created by downloadAllUpdates may apply,
            # and only after the user confirms in the UI.
            if str(notif_id) not in self._update_notification_ids:
                return False
            self.updateActionRequested.emit(str(notif_id), "applyUpdate")
            ok = True
        elif descriptor["action"] == "dismiss":
            if str(notif_id) in self._update_notification_ids:
                self.updateActionRequested.emit(str(notif_id), "dismiss")
                ok = True
            else:
                ok = self.dismissNotification(notif_id)
        else:
            ok = self._execute_action({
                "type": descriptor["action"],
                "target": descriptor["target"],
                "value": descriptor["target"],
            })
        self.log_service.record(
            f"Ação de notificação {descriptor['action']} · {descriptor['title']}",
            "info" if ok else "warn", "notifications",
        )
        self.featuresChanged.emit()
        return ok

    # ------------------------------------------------------------------
    # launcher
    @Property("QVariantList", notify=launcherChanged)
    def appsCatalog(self):
        return self._apps

    @Property("QVariantList", notify=launcherChanged)
    def externalApps(self):
        if self._safe_mode or not self._feature("enableExternalApps"):
            return []
        return self._external_apps

    @Property("QVariantList", notify=launcherChanged)
    def allApps(self):
        return self._apps + list(self.externalApps)

    @Slot(str, result=str)
    def appSource(self, app_id):
        meta = next((a for a in self._apps if a["id"] == app_id), None)
        if not meta:
            return ""
        if meta.get("store"):
            return self.store.source(app_id)
        return meta.get("source", "")

    @Slot()
    def refreshExternalApps(self):
        if self._safe_mode or not self._feature("enableExternalApps"):
            self.toastRequested.emit("Apps externos desativados")
            return
        self._external_apps = _scan_desktop_apps(rebuild_icons=True)
        self._prune_external_pins()
        self.launcherChanged.emit()
        self.toastRequested.emit(
            f"{len(self._external_apps)} apps do sistema encontrados"
        )

    @Slot(str)
    def launchExternal(self, app_id):
        if self._safe_mode or not self._feature("enableExternalApps"):
            self.toastRequested.emit("Apps externos desativados")
            return
        if not self._guard("system"):
            return
        meta = next((a for a in self._external_apps if a["id"] == app_id), None)
        if meta is None:
            return
        self._active_app = str(meta["id"])
        self.systemChanged.emit()
        if os.name == "nt":
            self.toastRequested.emit(
                f"{meta['name']} abre no Arch Linux ARM via .desktop"
            )
            return
        argv = _argv_for_command(meta.get("exec", ""))
        if not argv:
            self.toastRequested.emit("Comando deste app não é permitido")
            return
        try:
            subprocess.Popen(
                argv,
                cwd=str(pathlib.Path.home()),
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            self.toastRequested.emit(f"Abrindo {meta['name']}")
        except Exception as exc:
            self.toastRequested.emit(f"Falha ao abrir: {exc}")

    @Property("QVariantList", notify=launcherChanged)
    def pinnedApps(self):
        return self._pinned

    @Property("QVariantList", notify=launcherChanged)
    def dockApps(self):
        return self._dock

    @Property(int, notify=launcherChanged)
    def gridCols(self):
        try:
            return int(self.cfg.get("grid_cols", 4))
        except Exception:
            return 4

    @Property(int, notify=launcherChanged)
    def homeColumns(self):
        """Column count exported to QML as sys.homeColumns."""
        return self.gridCols

    @Slot(int)
    def setGrid(self, cols):
        if not self._guard("settings"):
            return
        cols = max(3, min(5, int(cols)))
        self.cfg.set("grid_cols", cols)
        self.launcherChanged.emit()
        self.toastRequested.emit(f"Grade ajustada para {cols} colunas")

    @Slot(str)
    def togglePin(self, app_id):
        if not self._guard("settings") or not self._pinnable(app_id):
            return
        if app_id in self._pinned:
            if len(self._pinned) <= 1:
                self.toastRequested.emit("Mantenha ao menos um app na Home")
                return
            self._pinned.remove(app_id)
        else:
            self._pinned.append(app_id)
        self.cfg.set("pinned", self._pinned)
        self.launcherChanged.emit()

    @Slot(str)
    def toggleDock(self, app_id):
        if not self._guard("settings") or not self._pinnable(app_id):
            return
        if app_id in self._dock:
            if len(self._dock) <= 1:
                self.toastRequested.emit("Mantenha ao menos um app no Dock")
                return
            self._dock.remove(app_id)
        else:
            if len(self._dock) >= 5:
                self.toastRequested.emit("O dock comporta 5 apps")
                return
            self._dock.append(app_id)
        self.cfg.set("dock", self._dock)
        self.launcherChanged.emit()

    @Slot(int, int)
    def movePinned(self, source, target):
        if not self._guard("settings"):
            return
        if 0 <= source < len(self._pinned) and 0 <= target < len(self._pinned):
            if source == target:
                return
            item = self._pinned.pop(source)
            self._pinned.insert(target, item)
            self.cfg.set("pinned", self._pinned)
            self.launcherChanged.emit()

    def _palette_icon(self, name, palette):
        """Baked mark for `name` in the active direction, or "" when absent."""
        try:
            direction = APP_ICON_DIRECTIONS[int(palette) % len(APP_ICON_DIRECTIONS)]
        except (TypeError, ValueError, IndexError):
            direction = APP_ICON_DIRECTIONS[0]
        variant = ICONS_ROOT / "generated" / direction / f"{name}.png"
        return variant.as_uri() if variant.exists() else ""

    @Slot(str, int, result=str)
    def appIconFor(self, app_id, palette):
        """Icon artwork for a palette direction, falling back to the copper build."""
        app_id = str(app_id)
        if app_id in APP_ICONS:
            artwork = self._palette_icon(app_id, palette)
            if artwork:
                return artwork
        return self.appIcon(app_id)

    @Slot(str, int, result=str)
    def glyphIconFor(self, glyph, palette):
        """Baked mark for a glyph name, so a Store app still joins the set."""
        glyph = str(glyph)
        if glyph not in APP_ICON_GLYPHS:
            return ""
        return self._palette_icon(glyph, palette)

    @Slot(str, result=str)
    def appIcon(self, app_id):
        """Absolute file URI for the icon: native, Store installed or Arch package."""
        app_id = str(app_id)
        path = APP_ICONS.get(app_id)
        if path is not None and path.exists():
            return path.as_uri()
        if app_id.startswith("ext:"):
            meta = next((a for a in self._external_apps if a["id"] == app_id), None)
            icon_path = str(meta.get("iconPath", "")) if meta else ""
            if icon_path and pathlib.Path(icon_path).is_file():
                return pathlib.Path(icon_path).as_uri()
            return ""
        if valid_app_id(app_id) and app_id not in BUILTIN_IDS:
            try:
                candidate = self.store.app_dir(app_id) / "icon.png"
            except UnsafeInput:
                return ""
            if candidate.exists():
                return candidate.as_uri()
        return ""

    @Slot(str, result=str)
    def appMeta(self, app_id):
        meta = next((a for a in self._apps if a["id"] == app_id), None)
        return json.dumps(meta or {}, ensure_ascii=False)

    # ------------------------------------------------------------------
    # ArchyOS Store
    @Property("QVariantList", notify=storeChanged)
    def storeApps(self):
        if self._safe_mode:
            return []
        result = []
        for meta in self.store.apps:
            item = dict(meta)
            item["installed"] = self.store.is_installed(meta.get("id", ""))
            result.append(item)
        return result

    @Property(bool, notify=storeChanged)
    def storeBusy(self):
        return bool(any(self._busy.values()))

    @Property(bool, notify=storeChanged)
    def storeUpdateAvailable(self):
        """True when an installed Store app has a newer hosted version."""
        if self._safe_mode or not self._feature("enableStoreUpdates"):
            return False
        try:
            return bool(self.store.update_available())
        except Exception:
            return False

    @Property(bool, notify=storeChanged)
    def storeOnline(self):
        return bool(self.store.online)

    @Property(int, notify=storeChanged)
    def storeProgressValue(self):
        return int(self._store_progress)

    @Property(str, notify=storeChanged)
    def storeMessage(self):
        return str(self._store_message)

    @Slot()
    def storeRefresh(self):
        if self._safe_mode or not self._guard("store"):
            return
        self._start_worker("refresh")

    @Slot(str)
    def storeInstall(self, app_id):
        if self._safe_mode:
            self.toastRequested.emit("Modo seguro: instalação bloqueada")
            return
        if not self._guard("store"):
            return
        self._start_worker("install", str(app_id))

    @Slot(str)
    def storeUninstall(self, app_id):
        if not self._guard("store"):
            return
        self._start_worker("uninstall", str(app_id))

    @Slot(str, result=str)
    def storeData(self, app_id):
        fallback = json.dumps({"items": [], "offline": True, "updated": ""})
        if not self._guard("store"):
            return fallback
        try:
            if not valid_app_id(app_id):
                return fallback
            path = safe_path(DATA_DIR / "cache", f"{app_id}.json")
            return path.read_text(encoding="utf-8")[:200_000]
        except (UnsafeInput, OSError, UnicodeError):
            return fallback

    @Slot(str)
    def storeFetch(self, app_id):
        if not self._guard("store"):
            return
        self._start_worker("fetch", str(app_id))

    @Slot(str)
    def storeRun(self, app_id):
        if not self._guard("store"):
            return
        meta = self.store.meta(str(app_id)) or {}
        command = str(meta.get("command") or "")
        if not command:
            self.toastRequested.emit("Use os ajustes do app dentro do ArchyOS")
            return
        if os.name == "nt":
            self.toastRequested.emit(f"{command} · disponível no Arch Linux ARM")
            return
        argv = _argv_for_command(command)
        if not argv:
            self.toastRequested.emit("Comando deste app não é permitido")
            return
        try:
            subprocess.Popen(
                argv,
                cwd=str(pathlib.Path.home()),
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            self.toastRequested.emit(f"Abrindo {meta.get('name', app_id)}")
        except Exception as exc:
            self.toastRequested.emit(f"Falha ao abrir: {exc}")

    # ------------------------------------------------------------------
    # Archy Cloud
    @Property(str, notify=cloudChanged)
    def cloudLastBackup(self):
        return str(self._cloud_status.get("last") or "Nunca")

    @Property(str, notify=cloudChanged)
    def cloudBytesText(self):
        value = int(self._cloud_status.get("bytes") or 0)
        if value >= 1024 * 1024:
            return f"{value / 1024 / 1024:.1f} MB"
        if value >= 1024:
            return f"{value / 1024:.0f} KB"
        return f"{value} B"

    @Property(bool, notify=cloudChanged)
    def cloudOnline(self):
        return bool(self._cloud_status.get("ok"))

    @Property(bool, notify=cloudChanged)
    def cloudBusy(self):
        return bool(self.cloud.busy or self._busy["cloud"])

    @Property(str, notify=cloudChanged)
    def cloudError(self):
        """Last Cloud/SSH error exported to QML as sys.cloudError."""
        return str(self.cloud.error or self._cloud_status.get("error") or "")

    @Property(bool, notify=cloudChanged)
    def cloudAuto(self):
        return bool(self._cloud_status.get("auto", self.cloud.auto))

    @Slot()
    def pinCloudHostKey(self):
        """Pin the VPS key on first use; no manual known_hosts entry needed."""
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return
        ok, message = self.cloud.pin_host_key()
        self.cloudChanged.emit()
        self.toastRequested.emit(message[:120])

    @Slot()
    def cloudBackup(self):
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return
        self._start_worker("backup")

    @Slot()
    def cloudRestore(self):
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return
        self._start_worker("restore")

    @Slot()
    def cloudRefresh(self):
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return
        self._start_worker("cloudstatus")

    @Slot(bool)
    def cloudSetAuto(self, enabled):
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return
        self.cloud.auto = bool(enabled)
        self.cfg.set("cloud_auto", self.cloud.auto)
        self._cloud_status["auto"] = self.cloud.auto
        self.cloudChanged.emit()
        self.toastRequested.emit(
            "Backup automático diário ativado" if self.cloud.auto else "Backup automático desativado"
        )

    def _check_auto_backup(self):
        if not self._feature("enableCloud"):
            return
        if not self.cloud.auto or not self._wifi or any(self._busy.values()):
            return
        today = time.strftime("%Y-%m-%d")
        if str(self.cfg.get("cloud_auto_day", "")) == today:
            return
        # The day is stamped only after the worker confirms a successful upload.
        self._auto_backup_pending = True
        self.toastRequested.emit("Archy Cloud · backup diário iniciado")
        self._start_worker("backup")

    # ------------------------------------------------------------------
    # Cofre, 2FA, calculadora e desenhos
    @Property("QVariantList", notify=launcherChanged)
    def vaultEntries(self):
        return self.vault.all()

    @Property(bool, notify=launcherChanged)
    def vaultUnlocked(self):
        return bool(self.vault.is_unlocked)

    def _vault_recent(self):
        """Secrets are only revealed shortly after a successful credential."""
        return (
            self.vault.is_unlocked
            and (time.monotonic() - self._vault_unlocked_at) <= VAULT_AUTH_TTL
        )

    def _credential_ok(self, secret):
        """Verify the credential with throttling and unlock the encrypted vault."""
        try:
            self._rate_limiter.check()
        except RuntimeError as exc:
            self.toastRequested.emit(str(exc)[:110])
            return False
        secret = str(secret or "")
        ok = bool(secret) and verify_secret(secret, self._lock_hash)
        if ok and not self.vault.is_unlocked:
            ok = self.vault.unlock(secret)
        if ok:
            self._rate_limiter.record_success()
            self._vault_unlocked_at = time.monotonic()
        else:
            self._rate_limiter.record_failure()
        return ok

    @Slot(str, result=bool)
    def unlockVault(self, secret):
        if not self._guard("vault"):
            return False
        ok = self._credential_ok(secret)
        if ok:
            self.launcherChanged.emit()
            self.toastRequested.emit("Cofre desbloqueado")
        else:
            self.toastRequested.emit("Credencial incorreta")
        return ok

    @Slot(str, str, str, str)
    def vaultAdd(self, title, login, secret, otp):
        if not self._guard("vault"):
            return
        if not self.vault.is_unlocked:
            self.toastRequested.emit("Desbloqueie o cofre antes de salvar")
            return
        self.vault.add(title, login, secret, otp)
        self.launcherChanged.emit()
        self.toastRequested.emit("Entrada salva no cofre")

    @Slot(str)
    def vaultRemove(self, entry_id):
        if not self._guard("vault"):
            return
        if not self.vault.is_unlocked:
            self.toastRequested.emit("Desbloqueie o cofre antes de remover")
            return
        if self.vault.remove(entry_id):
            self.launcherChanged.emit()
            self.toastRequested.emit("Entrada removida")

    @Slot(str, result=str)
    def vaultSecret(self, entry_id):
        if not self._guard("vault") or not self._vault_recent():
            self.toastRequested.emit("Digite a credencial para revelar o segredo")
            return ""
        entry = self.vault.get(entry_id)
        return str(entry.get("secret", "")) if entry else ""

    @Slot(str, result=str)
    def vaultTotp(self, entry_id):
        if not self._guard("vault") or not self._vault_recent():
            self.toastRequested.emit("Digite a credencial para gerar o código")
            return "------"
        entry = self.vault.get(entry_id)
        return self.vault.totp(entry.get("otp", "")) if entry else "------"

    @Slot(int, bool, bool, bool, result=str)
    def vaultGenerate(self, length, upper, digits=True, symbols=True):
        return self.vault.generate(length, upper, digits, symbols)

    @Slot(str, result=str)
    def calculate(self, expression):
        try:
            return str(_calculate(expression))
        except Exception:
            return "Erro"

    @Slot(str, result=bool)
    def saveDrawing(self, data_url):
        if not self._guard("cloud"):
            return False
        prefix = "data:image/png;base64,"
        raw = str(data_url or "")
        if not raw.startswith(prefix):
            return False
        encoded = raw[len(prefix):].strip()
        if not encoded or len(encoded) > 2 * 1024 * 1024:
            return False
        try:
            image = base64.b64decode(encoded, validate=True)
        except (ValueError, binascii.Error):
            return False
        if not image.startswith(b"\x89PNG\r\n\x1a\n") or len(image) > 1_500_000:
            return False
        try:
            folder = safe_path(DATA_DIR, "drawings")
            folder.mkdir(parents=True, exist_ok=True)
            path = safe_path(folder, f"desenho-{int(time.time() * 1000)}.png")
            atomic_write_bytes(path, image)
            self.toastRequested.emit("Desenho salvo no Archy Cloud")
            return True
        except (UnsafeInput, OSError):
            return False

    # ------------------------------------------------------------------
    # security
    @Property(bool, notify=statsChanged)
    def lockEnabled(self):
        return self._lock_enabled

    @Property(str, notify=statsChanged)
    def lockMode(self):
        return self._lock_mode

    @Slot(bool)
    def setLockEnabled(self, enabled):
        if not self._guard("settings"):
            return
        self._lock_enabled = bool(enabled)
        self.cfg.set("lock_enabled", self._lock_enabled)
        self.statsChanged.emit()
        self.toastRequested.emit(
            "Bloqueio por credencial ativado" if enabled else "Desbloqueio por gesto"
        )

    @Slot(str, str, result=bool)
    def setCredential(self, mode, secret):
        if not self._guard("settings"):
            return False
        mode = "password" if str(mode) == "password" else "pin"
        secret = str(secret or "")
        if mode == "pin":
            if len(secret) != 4 or not secret.isdigit():
                self.toastRequested.emit("O PIN precisa de 4 dígitos")
                return False
        elif len(secret) < 4:
            self.toastRequested.emit("A senha precisa de ao menos 4 caracteres")
            return False

        # The vault key comes from this credential: re-encrypt it in place
        # instead of silently leaving old ciphertext behind.
        try:
            if self.vault.is_unlocked:
                if not self.vault.rekey(secret):
                    raise RuntimeError("Falha ao recriptografar o cofre")
                self._vault_unlocked_at = time.monotonic()
            elif not self._lock_hash and not self.vault.has_sealed_data:
                if not self.vault.unlock(secret):
                    raise RuntimeError("Falha ao abrir o cofre")
                self._vault_unlocked_at = time.monotonic()
            elif self.vault.has_sealed_data:
                self.toastRequested.emit("Desbloqueie o cofre antes de trocar a credencial")
                return False
        except Exception as exc:
            self.toastRequested.emit(str(exc)[:110])
            return False

        self._lock_hash = hash_secret(secret)
        self._lock_mode = mode
        self._lock_enabled = True
        self.cfg.set("lock_hash", self._lock_hash)
        self.cfg.set("lock_mode", mode)
        self.cfg.set("lock_enabled", True)
        self._rate_limiter.record_success()
        self.statsChanged.emit()
        self.launcherChanged.emit()
        self.toastRequested.emit("PIN atualizado" if mode == "pin" else "Senha atualizada")
        return True

    @Slot(str, result=bool)
    def verifyCredential(self, secret):
        return self._credential_ok(str(secret or ""))

    # ------------------------------------------------------------------
    # item 7 · touch calibration
    @Property("QVariantList", notify=featuresChanged)
    def calibrationPoints(self):
        return self.calibration.status()["points"]

    @Property("QVariantList", notify=featuresChanged)
    def calibrationTargets(self):
        return self.calibration.targets()

    @Property(str, notify=featuresChanged)
    def calibrationMessage(self):
        return str(self.calibration.message)

    @Slot(float, float, result=bool)
    def addCalibrationPoint(self, x, y):
        if not self._guard("settings"):
            return False
        ok = self.calibration.add_point(x, y)
        self.featuresChanged.emit()
        if not ok:
            self.toastRequested.emit(self.calibration.message[:110])
        return ok

    @Slot(result=bool)
    def resetCalibration(self):
        if not self._guard("settings"):
            return False
        ok = self.calibration.reset()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.calibration.message)
        return ok

    @Slot(result=bool)
    def applyCalibration(self):
        if not self._guard("settings"):
            return False
        ok = self.calibration.apply()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.calibration.message[:110])
        self._log(self.calibration.message, "info" if ok else "warn", "settings")
        return ok

    # ------------------------------------------------------------------
    # items 8-9 · display and hardware self-test
    @Property("QVariantList", notify=featuresChanged)
    def hardwareTests(self):
        return list(self.selftest.results)

    def _selftest_context(self):
        return {
            "display": self.display_service.status(),
            "calibration": self.calibration.status(),
            "network": {"ssid": self.net.ssid, "ip": self.net.local_ip()},
            "bluetooth": self._bt_devices,
            "ssh": self._ssh,
            "store": {"online": self.store.online, "count": len(self.store.apps)},
            "cloud": {
                "configured": bool(self.cfg.get("cloud_host", "")),
                "last": (self.cloud.last or {}).get("created", ""),
            },
        }

    @Slot(str, result=bool)
    def runHardwareTest(self, name):
        check = str(name or "").strip()
        if check not in HW_CHECKS:
            check = ""
        self.selftest.run(check, self._selftest_context())
        self.featuresChanged.emit()
        result = self.selftest.results[-1] if check else None
        self.toastRequested.emit(
            result["detail"][:110] if result else "Auto-teste concluído"
        )
        return bool(result["ok"]) if result else all(
            item["ok"] for item in self.selftest.results
        )

    @Slot(result=str)
    def hardwareReport(self):
        if not self.selftest.results:
            self.selftest.run("", self._selftest_context())
        text = self.selftest.report()
        self.featuresChanged.emit()
        return text

    # ------------------------------------------------------------------
    # items 10-11 · Spotlight and widgets
    @Slot(str, result="QVariantList")
    def spotlight(self, query):
        self.search.apps = self.allApps
        self.search.notes = self.notes_store.all()
        return self.search.query(query)

    @Property(bool, notify=featuresChanged)
    def widgetsEnabled(self):
        return bool(self._feature("enableWidgets") and self.widgets.enabled)

    @Property("QVariantList", notify=featuresChanged)
    def widgetData(self):
        if not self.widgetsEnabled:
            return []
        return self.widgets.data(self._automation_snapshot())

    # ------------------------------------------------------------------
    # item 12 · actionable notifications
    @Slot("QVariant", result=bool)
    def notificationPostJson(self, payload):
        return self.postNotification(payload)

    # ------------------------------------------------------------------
    # item 14 · Arquivos trash
    @Slot(result="QVariantList")
    def trashList(self):
        return self.trash.list()

    @Slot(str, result=bool)
    def moveToTrash(self, path):
        if not self._guard("files"):
            return False
        ok = self.trash.move(path)
        self.refreshFiles()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.trash.message or ("Movido para a lixeira" if ok else "Falha"))
        return ok

    @Slot(str, result=bool)
    def restoreFromTrash(self, entry_id):
        if not self._guard("files"):
            return False
        ok = self.trash.restore(entry_id)
        self.refreshFiles()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.trash.message or ("Restaurado" if ok else "Falha"))
        return ok

    @Slot(result=bool)
    def emptyTrash(self):
        if not self._guard("files"):
            return False
        ok = self.trash.empty()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.trash.message or ("Lixeira esvaziada" if ok else "Falha"))
        return ok

    # ------------------------------------------------------------------
    # item 15 · passive pen gestures (XPT2046 resistive panel, no pen button)
    @Property(bool, notify=featuresChanged)
    def penGesturesEnabled(self):
        return bool(self._feature("enablePenGestures") and self.pen.enabled)

    @Slot(bool, result=bool)
    def setPenGesturesEnabled(self, enabled):
        if not self._guard("settings"):
            return False
        self.pen.set_enabled(bool(enabled))
        self.featuresChanged.emit()
        self.toastRequested.emit(self.pen.message[:110])
        return self.pen.enabled

    @Property(bool, notify=featuresChanged)
    def penButtonAvailable(self):
        """Only true for an explicitly configured external GPIO line."""
        return bool(self.pen.button_available and os.name != "nt")

    def _pen_go_back(self, label):
        self.penBackRequested.emit()
        self.toastRequested.emit(f"Voltar · {label}")
        self._notify("Caneta", f"Gesto {label} · voltar", "back")
        if self._fullscreen_app:
            return self.exitFullscreen()
        if self._active_app:
            return self.closeApp(self._active_app)
        return True

    @Slot(str, float, float, float, float, result=bool)
    def penGesture(self, name, x1, y1, x2, y2):
        if not self.penGesturesEnabled:
            self.toastRequested.emit("Gestos com caneta desativados")
            return False
        result = self.pen.gesture(name, x1, y1, x2, y2)
        if not result:
            self.toastRequested.emit(self.pen.message[:110])
            return False
        action = result["action"]
        if action == "goBack":
            self._pen_go_back(result["label"])
        elif action == "openDrawing":
            target = "draw" if self._valid_app("draw") else "notes"
            self.openApp(target)
            self.toastRequested.emit("Modo desenho")
        else:
            self.toastRequested.emit("Seleção pela caneta")
        self._log(f"Gesto de caneta: {result['name']}", "debug", "pen")
        self.featuresChanged.emit()
        return True

    @Slot(result=bool)
    def pollPenButton(self):
        """Optional external GPIO button, never a stylus barrel button."""
        if not self.penButtonAvailable:
            return False
        result = self.pen.poll_button()
        if not result:
            return False
        self._pen_go_back(result["label"])
        return True

    # ------------------------------------------------------------------
    # item 16 · keyboard modes and local suggestions
    @Property(str, notify=featuresChanged)
    def keyboardMode(self):
        return self.keyboard.mode

    @Slot(str, result=bool)
    def setKeyboardMode(self, mode):
        ok = self.keyboard.set_mode(mode)
        self.featuresChanged.emit()
        if not ok:
            self.toastRequested.emit(self.keyboard.message[:110])
        return ok

    @Slot(str, result="QVariantList")
    def keyboardSuggestions(self, word):
        return self.keyboard.suggestions(word, self._active_app)

    @Slot(str, result=str)
    def nextKeyboardField(self, current):
        return self.keyboard.next_field(current)

    # ------------------------------------------------------------------
    # items 17-22 · Store metadata, favorites, collections and consent
    @Property("QVariantList", notify=storeChanged)
    def storeUpdates(self):
        if self._safe_mode:
            return []
        return self.store.updates()

    @Property("QVariantList", notify=storeChanged)
    def storeFavorites(self):
        if self._safe_mode:
            return []
        return self.store.favorites_list()

    @Slot(str, result=bool)
    def toggleFavorite(self, app_id):
        if self._safe_mode:
            return False
        ok = self.store.toggle_favorite(app_id)
        if ok:
            self.storeChanged.emit()
            self.featuresChanged.emit()
        return ok

    @Property("QVariantList", notify=storeChanged)
    def recentInstalled(self):
        if self._safe_mode:
            return []
        return self.store.recent_installed()

    @Property("QVariantList", notify=storeChanged)
    def storeCollections(self):
        if self._safe_mode:
            return []
        return self.store.collections()

    @Slot("QVariant", result=bool)
    def addStoreCollection(self, payload):
        if self._safe_mode:
            return False
        ok = self.store.add_collection(payload)
        if ok:
            self.storeChanged.emit()
            self.featuresChanged.emit()
        return ok

    @Property(bool, notify=storeChanged)
    def offlineCacheEnabled(self):
        return bool(self._feature("enableOfflineCache") and self.store.offline_cache)

    @Slot(bool, result=bool)
    def setOfflineCacheEnabled(self, enabled):
        self.store.set_offline_cache(bool(enabled))
        self.storeChanged.emit()
        self.featuresChanged.emit()
        return self.offlineCacheEnabled

    @Slot(str, result="QVariant")
    def dependencyPrompt(self, app_id):
        if self._safe_mode:
            return {}
        return self.store.dependency_prompt(app_id)

    @Slot(str, bool, result=bool)
    def confirmDependencies(self, app_id, accepted):
        if self._safe_mode:
            return False
        ok = self.store.confirm_dependencies(app_id, bool(accepted))
        self.storeChanged.emit()
        self.featuresChanged.emit()
        return ok

    # ------------------------------------------------------------------
    # items 23-26 · recovery codes, TOTP and selective cloud restore
    @Slot(result="QVariantList")
    def recoveryCodes(self):
        if not self._vault_recent():
            return []
        return self.recovery.codes()

    @Slot(result=bool)
    def regenerateRecoveryCodes(self):
        if not self._guard("vault") or not self._vault_recent():
            return False
        ok = self.recovery.regenerate()
        self.launcherChanged.emit()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.recovery.message[:110])
        return ok

    @Slot(str, result=bool)
    def redeemRecoveryCode(self, code):
        if not self._guard("vault") or not self._vault_recent():
            return False
        ok = self.recovery.redeem(code)
        self.launcherChanged.emit()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.recovery.message[:110])
        return ok

    @Property("QVariantList", notify=launcherChanged)
    def totpAccounts(self):
        if not self._vault_recent():
            return []
        return self.totp.accounts()

    @Slot(str, result=bool)
    def addTotpAccount(self, uri):
        if not self._guard("vault") or not self._vault_recent():
            return False
        ok = self.totp.add(uri)
        self.launcherChanged.emit()
        self.featuresChanged.emit()
        self.toastRequested.emit(self.totp.message[:110])
        return ok

    @Slot(str, result=bool)
    def removeTotpAccount(self, account_id):
        if not self._guard("vault") or not self._vault_recent():
            return False
        ok = self.totp.remove(account_id)
        self.launcherChanged.emit()
        self.featuresChanged.emit()
        return ok

    @Slot(str, result=str)
    def totpCode(self, account_id):
        if not self._vault_recent():
            return "------"
        return self.totp.code(account_id)

    @Slot(result="QVariant")
    def restorePreview(self):
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return {"ok": False, "error": "Cloud indisponível"}
        return self.cloud.restore_preview()

    @Slot("QVariant", result=bool)
    def applySelectiveRestore(self, selectionJson):
        if not self._feature("enableCloud") or not self._guard("cloud"):
            return False
        ok, message = self.cloud.apply_selective_restore(selectionJson)
        self.cloudChanged.emit()
        self.toastRequested.emit(str(message)[:110])
        self._log(str(message), "info" if ok else "warn", "cloud")
        return ok

    @Property("QVariant", notify=cloudChanged)
    def backupRetention(self):
        return self.cloud.retention()

    @Slot("QVariant", result=bool)
    def setBackupRetention(self, payload):
        if not self._guard("cloud"):
            return False
        ok = self.cloud.set_retention(payload)
        if ok:
            self.cloudChanged.emit()
            self.toastRequested.emit("Retenção de backups atualizada")
        return ok

    # ------------------------------------------------------------------
    # items 28-30 · automations, alerts and power profiles
    @Property("QVariantList", notify=featuresChanged)
    def automations(self):
        if not self._feature("enableAutomations"):
            return []
        return self.automation.all()

    @Slot("QVariant", result=bool)
    def addAutomation(self, payload):
        if not self._feature("enableAutomations") or not self._guard("settings"):
            return False
        ok = self.automation.add(payload)
        self.featuresChanged.emit()
        self.toastRequested.emit(self.automation.message[:110])
        return ok

    @Slot(str, result=bool)
    def removeAutomation(self, rule_id):
        ok = self.automation.remove(rule_id)
        self.featuresChanged.emit()
        return ok

    @Slot(result=bool)
    def runAutomations(self):
        if not self._feature("enableAutomations"):
            return False
        actions = self.automation.evaluate(self._automation_snapshot(), force=True)
        self._run_automation_actions(actions)
        self.featuresChanged.emit()
        return bool(actions)

    @Slot(str, result=bool)
    def evaluateAutomation(self, rule_id):
        if not self._feature("enableAutomations"):
            return False
        action = self.automation.evaluate_one(rule_id, self._automation_snapshot())
        if not action:
            return False
        self._execute_action(action)
        self.featuresChanged.emit()
        return True

    @Property("QVariantList", notify=featuresChanged)
    def alertRules(self):
        if not self._feature("enableAlerts"):
            return []
        return self.alerts.all()

    @Slot("QVariant", result=bool)
    def setAlertRule(self, payload):
        if not self._feature("enableAlerts") or not self._guard("settings"):
            return False
        ok = self.alerts.set(payload)
        self.featuresChanged.emit()
        self.toastRequested.emit(self.alerts.message[:110])
        return ok

    @Property(str, notify=featuresChanged)
    def powerProfile(self):
        return self.power.profile

    @Slot(str, result=bool)
    def setPowerProfile(self, name):
        if not self._feature("enableEcoMode") and str(name).lower() == "eco":
            self.toastRequested.emit("Modo economia desativado")
            return False
        ok = self.power.set(name)
        if ok:
            self._eco = self.power.profile == "eco"
            try:
                self._monitor.set_interval(self.power.interval())
            except Exception:
                pass
            self.statsChanged.emit()
            self.featuresChanged.emit()
            self._notify("Energia", self.power.message, "power")
        return ok

    # ------------------------------------------------------------------
    # item 31 · logs
    @Slot("QVariant", result="QVariantList")
    def logs(self, filterJson=None):
        return self.log_service.query(filterJson)

    @Slot(result=bool)
    def exportLogs(self):
        target = self.log_service.export()
        self.featuresChanged.emit()
        if target:
            self.toastRequested.emit(f"Log exportado · {os.path.basename(target)}")
        return bool(target)

    # ------------------------------------------------------------------
    # items 33-35 · release notes and screenshots
    @Property(str, notify=featuresChanged)
    def releaseNotes(self):
        return self.release_notes.text

    @Slot(result=bool)
    def generateReleaseNotes(self):
        ok, text = self.release_notes.generate()
        self.release_notes.text = text
        self.featuresChanged.emit()
        self.toastRequested.emit(self.release_notes.message[:110])
        return ok

    @Property("QVariantList", notify=featuresChanged)
    def screenshots(self):
        return self.release_notes.screenshots()

    @Slot(str, result=bool)
    def takeScreenshot(self, name):
        ok, _path = self.release_notes.take_screenshot(name)
        self.featuresChanged.emit()
        if not ok:
            self.toastRequested.emit(self.release_notes.message[:110])
        return ok

    @Slot(str, result=str)
    def screenshotPath(self, name):
        label = str(name or "")
        for item in self.release_notes.screenshots():
            if item["id"] == label or item["name"] == label:
                return str(item["path"])
        return ""

    @Slot(str, str, result=bool)
    def saveScreenshotData(self, name, data_url):
        ok = self.release_notes.save_screenshot(name, data_url)
        if ok:
            self.featuresChanged.emit()
        return ok

    # ------------------------------------------------------------------
    # fullscreen apps and the documented way back to Home
    @Property("QVariantList", notify=featuresChanged)
    def fullscreenApps(self):
        if not self._fullscreen_app:
            return []
        return [dict(meta) for meta in self._apps if meta["id"] == self._fullscreen_app]

    @Property(bool, notify=featuresChanged)
    def systemBarsHidden(self):
        return bool(self._fullscreen_app)

    @Property(str, constant=True)
    def fullscreenShortcut(self):
        return self._fullscreen_shortcut

    @Slot(str, result=bool)
    def requestFullscreen(self, app_id):
        if not self._valid_app(str(app_id)):
            return False
        self._fullscreen_app = str(app_id)
        self.openApp(self._fullscreen_app)
        self.systemChanged.emit()
        self.featuresChanged.emit()
        self.toastRequested.emit(
            f"{self._fullscreen_app} em tela cheia · {self._fullscreen_shortcut}"
        )
        return True

    @Slot(result=bool)
    def exitFullscreen(self):
        self._fullscreen_app = ""
        self._active_app = ""
        self.systemChanged.emit()
        self.featuresChanged.emit()
        self.toastRequested.emit("Voltando à Home")
        return True

    @Slot(result=bool)
    def returnHome(self):
        self.exitFullscreen()
        self.closeAllApps()
        return True

    # ------------------------------------------------------------------
    # lifecycle
    @Slot()
    def shutdown(self):
        """Stop worker threads before Qt tears the application down."""
        try:
            self._monitor.stop()
        except Exception:
            pass
        try:
            if self._runner is not None and self._runner.isRunning():
                self._runner.kill()
                self._runner.wait(800)
        except Exception:
            pass
        for thread, _worker in list(self._workers):
            try:
                if thread.isRunning():
                    thread.quit()
                    thread.wait(800)
            except Exception:
                pass
        try:
            if self.share.running:
                self.share.stop()
        except Exception:
            pass

    # ------------------------------------------------------------------
    # power
    @Slot(str)
    def powerAction(self, action):
        action = (action or "").upper()
        if action in ("REBOOT", "SHUTDOWN") and not self._guard("system"):
            return
        if action == "LOCK":
            self.lockRequested.emit()
        elif action == "EXIT":
            QTimer.singleShot(120, QCoreApplication.quit)
        elif os.name != "nt" and action in ("REBOOT", "SHUTDOWN"):
            try:
                subprocess.run(
                    ["systemctl", "reboot" if action == "REBOOT" else "poweroff"],
                    timeout=10,
                    check=False,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            except Exception as exc:
                self.toastRequested.emit(f"Falha ao {action.lower()}: {exc}")
        else:
            labels = {
                "REBOOT": "Reiniciar",
                "SHUTDOWN": "Desligar",
            }
            self.toastRequested.emit(
                f"{labels.get(action, action)} solicitado (simulador)"
            )

    # ------------------------------------------------------------------
    # keyboard suggestions
    @Slot(str, str, result="QVariantList")
    def suggestions(self, app_id, text):
        text = text or ""
        word = text.split(" ")[-1] if text else ""
        if app_id == "terminal":
            commands = [
                "ls -la",
                "cd ..",
                "sudo apt update",
                "df -h",
                "ps aux",
                "htop",
                "uname -a",
                "python3 main.py",
            ]
            matches = [c for c in commands if c.startswith(word) and c != word]
            return (matches + ["/", "-", "@"])[:3]
        if app_id == "wifi":
            return ["@gmail.com", "@hotmail.com", ".local", "-2.4G"][:3]
        if app_id == "files":
            return ["Notas", ".txt", ".json"][:3]
        pool = ["de", "para", "ArchyOS", "@", ".", "/"]
        return pool[:3]

    # ------------------------------------------------------------------
    # selected apps: generic QML contract and specific Settings features
    def _notify_app_data(self, app_id, action=""):
        """Announce a state change without touching the QML thread."""
        self.appDataChanged.emit(str(app_id or "*"))
        self.appDataRefresh.emit()
        self.featuresChanged.emit()
        return action

    def _feature_guard(self, app_id, capability=None):
        """Only the owning app (or the shell) may drive an app feature."""
        app_id = str(app_id or "")
        if app_id not in self.app_features.CAPABILITIES:
            return False
        active = str(self._active_app or "")
        if active and active != app_id and not app_permissions.is_trusted(active):
            return self._denied(capability or "system")
        if capability and active and not self._permitted(capability):
            return self._denied(capability)
        return True

    def _feature_guard_any(self, app_id, capabilities):
        """Ownership check plus any one of several accepted capabilities."""
        app_id = str(app_id or "")
        if not self._feature_guard(app_id, None):
            return False
        active = str(self._active_app or "")
        if not active or app_permissions.is_trusted(active):
            return True
        if any(self._permitted(cap) for cap in capabilities):
            return True
        return self._denied("system")

    @Slot(str, result="QVariant")
    def appData(self, app_id):
        """One data shape for the shared rich.qml template."""
        return self.app_features.data(str(app_id or ""))

    @Slot(str, str, str, result=bool)
    def appAction(self, app_id, action, payloadJson=""):
        """Allowlisted action dispatcher, checked against activeApp."""
        app_id, action = str(app_id or ""), str(action or "")
        if not self.app_features.allowed(app_id, action):
            self.toastRequested.emit("Ação não disponível")
            return False
        if app_id == "pacman":
            allowed = self._feature_guard_any(app_id, ("system", "store"))
        else:
            allowed = self._feature_guard(
                app_id, self.app_features.capabilities(app_id, action)
            )
        if not allowed:
            return False
        done = bool(self.app_features.handle(app_id, action, payloadJson))
        if done:
            self._notify_app_data(app_id, action)
        return done

    # -- mail (57) -------------------------------------------------------
    @Property("QVariantList", notify=appDataRefresh)
    def mailAccounts(self):
        return self.app_features.mail.accounts()

    @Property("QVariantList", notify=appDataRefresh)
    def mailMessages(self):
        return self.app_features.mail.messages()

    @Slot(str, result=bool)
    def addMailAccount(self, json):
        if not self._feature_guard("mail", "network"):
            return False
        done = self.app_features.mail.add_account(json)
        if done:
            self._notify_app_data("mail", "add-account")
        return done

    @Slot(result=bool)
    def syncMail(self):
        if not self._feature_guard("mail", "network"):
            return False
        done = self.app_features.mail.sync()
        if done:
            self._notify_app_data("mail", "sync")
        return done

    @Slot(str, result=bool)
    def sendMail(self, json):
        if not self._feature_guard("mail", "network"):
            return False
        done = self.app_features.mail.send(json)
        if done:
            self._notify_app_data("mail", "send")
        return done

    # -- browser (41) ----------------------------------------------------
    @Property("QVariantList", notify=appDataRefresh)
    def browserBookmarks(self):
        return self.app_features.browser.bookmarks()

    @Property(str, notify=appDataRefresh)
    def browserHome(self):
        return self.app_features.browser.home

    @Slot(str, str, result=bool)
    def addBookmark(self, url, label=""):
        if not self._feature_guard("browser", "files"):
            return False
        done = self.app_features.browser.add_bookmark(url, label)
        if done:
            self._notify_app_data("browser", "bookmark")
        return done

    @Slot(str, result=bool)
    def removeBookmark(self, id):
        if not self._feature_guard("browser", "files"):
            return False
        done = self.app_features.browser.remove_bookmark(id)
        if done:
            self._notify_app_data("browser", "remove-bookmark")
        return done

    @Slot(str, result="QVariantList")
    def browserSearch(self, q):
        if not self._feature_guard("browser", "network"):
            return []
        results = self.app_features.browser.search(q)
        self._notify_app_data("browser", "search")
        return results

    # -- hashgen / taxcalc ----------------------------------------------
    @Slot(str, str, result=str)
    def hashText(self, text, algo="sha256"):
        if not self._feature_guard("hashgen"):
            return ""
        return self.app_features.hasher.hash_text(text, algo)

    @Slot(str, str, result=str)
    def hashFile(self, path, algo="sha256"):
        if not self._feature_guard("hashgen", "files"):
            return ""
        return self.app_features.hasher.hash_file(path, algo)

    @Property("QVariantList", notify=appDataRefresh)
    def taxBrackets(self):
        return self.app_features.tax.brackets()

    @Slot(str, result="QVariant")
    def calcTax(self, json):
        if not self._feature_guard("taxcalc"):
            return {}
        result = self.app_features.tax.calculate(json)
        self._notify_app_data("taxcalc", "calc")
        return result

    # -- pacman / torrent ------------------------------------------------
    @Property("QVariantList", notify=appDataRefresh)
    def packages(self):
        return self.app_features.packages.packages()

    @Slot(str, str, result=bool)
    def packageAction(self, action, name=""):
        action = str(action or "")
        if action not in self.app_features.ALLOWED["pacman"]:
            return False
        if not self._feature_guard_any("pacman", ("system", "store")):
            return False
        done = self.app_features.packages.action(action, name)
        if done:
            self._notify_app_data("pacman", action)
        return done

    @Property("QVariantList", notify=appDataRefresh)
    def torrents(self):
        return self.app_features.torrent.items()

    @Slot(str, result=bool)
    def addTorrent(self, uri):
        if not self._feature_guard("torrent", "network"):
            return False
        done = self.app_features.torrent.add(uri)
        if done:
            self._notify_app_data("torrent", "add")
        return done

    @Slot(str, str, result=bool)
    def torrentAction(self, id, action):
        action = str(action or "")
        if action not in self.app_features.ALLOWED["torrent"] or action == "add":
            return False
        if not self._feature_guard("torrent", "network"):
            return False
        done = self.app_features.torrent.action(id, action)
        if done:
            self._notify_app_data("torrent", action)
        return done

    # -- stopwatch -------------------------------------------------------
    @Property("QVariant", notify=appDataRefresh)
    def stopwatchState(self):
        return self.app_features.stopwatch.state()

    @Slot(result=bool)
    def startStopwatch(self):
        if not self._feature_guard("stopwatch"):
            return False
        done = self.app_features.stopwatch.start()
        if done:
            self._notify_app_data("stopwatch", "start")
        return done

    @Slot(result=bool)
    def pauseStopwatch(self):
        if not self._feature_guard("stopwatch"):
            return False
        done = self.app_features.stopwatch.pause()
        if done:
            self._notify_app_data("stopwatch", "pause")
        return done

    @Slot(result=bool)
    def resetStopwatch(self):
        if not self._feature_guard("stopwatch"):
            return False
        done = self.app_features.stopwatch.reset()
        if done:
            self._notify_app_data("stopwatch", "reset")
        return done

    @Slot(result=bool)
    def lapStopwatch(self):
        if not self._feature_guard("stopwatch"):
            return False
        done = self.app_features.stopwatch.lap()
        if done:
            self._notify_app_data("stopwatch", "lap")
        return done

    # -- display firmware / fonts / auto theme --------------------------
    @Property("QVariant", notify=appDataRefresh)
    def displayFirmware(self):
        return self.display_firmware.info()

    @Slot(result=bool)
    def flashDisplayFirmware(self):
        active = str(self._active_app or "")
        if active and not app_permissions.is_trusted(active):
            return self._denied("system")
        if active and not self._permitted("system"):
            return self._denied("system")
        done = self.display_firmware.flash()
        if done:
            self._notify_app_data("settings", "flash-firmware")
        return done

    @Property("QVariantList", notify=appDataRefresh)
    def fonts(self):
        return self.font_service.fonts()

    @Property(str, notify=appDataRefresh)
    def currentFont(self):
        return self.font_service.current

    @Slot(str, result=bool)
    def setFont(self, name):
        active = str(self._active_app or "")
        if active and not app_permissions.is_trusted(active) and not self._permitted("settings"):
            return self._denied("settings")
        done = self.font_service.set_font(name)
        if done:
            self._notify_app_data("settings", "set-font")
        return done

    @Property(bool, notify=appDataRefresh)
    def autoTheme(self):
        return self.auto_theme.enabled

    @Property("QVariant", notify=appDataRefresh)
    def autoThemeInfo(self):
        return self.auto_theme.info()

    @Property(int, notify=appDataRefresh)
    def autoThemePalette(self):
        return int(self._auto_theme_palette or 0)

    @Slot(bool, result=bool)
    def setAutoTheme(self, enabled):
        active = str(self._active_app or "")
        if active and not app_permissions.is_trusted(active) and not self._permitted("settings"):
            return self._denied("settings")
        done = self.auto_theme.set_enabled(enabled)
        if done:
            palette = self.auto_theme.apply()
            if palette is not None:
                self._auto_theme_palette = palette
                self.cfg.set("theme", palette)
                self.themePaletteRequested.emit(palette)
            self._notify_app_data("settings", "auto-theme")
        return done

    @Slot(int, result=bool)
    def choosePalette(self, index):
        """Manual palette pick.

        It also switches the automatic theme off: otherwise the day/night
        service would overwrite the choice on the next launch, which is exactly
        the \"my palette keeps reverting\" case.
        """
        active = str(self._active_app or "")
        if active and not app_permissions.is_trusted(active) and not self._permitted("settings"):
            return self._denied("settings")
        try:
            index = int(index)
        except (TypeError, ValueError):
            return False
        if self.auto_theme.enabled:
            self.auto_theme.set_enabled(False)
        self._auto_theme_palette = None
        self.cfg.set("theme", index)
        self.themePaletteRequested.emit(index)
        self.appDataRefresh.emit()
        return True

    # -- gallery / music / diagnostics ----------------------------------
    @Property("QVariantList", notify=appDataRefresh)
    def photoClusters(self):
        return self.app_features.gallery.clusters()

    @Slot(result=bool)
    def scanGallery(self):
        if not self._feature_guard("gallery", "files"):
            return False
        done = self.app_features.gallery.scan()
        if done:
            self._notify_app_data("gallery", "scan")
        return done

    @Property("QVariantList", notify=appDataRefresh)
    def musicQueue(self):
        return self.app_features.music.queue()

    @Slot(str, result=bool)
    def musicPlay(self, id):
        if not self._feature_guard("music"):
            return False
        done = self.app_features.music.play(id)
        if done:
            self._notify_app_data("music", "play")
        return done

    @Slot(result=bool)
    def musicNext(self):
        if not self._feature_guard("music"):
            return False
        done = self.app_features.music.next()
        if done:
            self._notify_app_data("music", "next")
        return done

    @Slot(result=bool)
    def musicPrev(self):
        if not self._feature_guard("music"):
            return False
        done = self.app_features.music.prev()
        if done:
            self._notify_app_data("music", "prev")
        return done

    @Slot(bool, result=bool)
    def musicShuffle(self, enabled):
        if not self._feature_guard("music"):
            return False
        done = self.app_features.music.shuffle(enabled)
        if done:
            self._notify_app_data("music", "shuffle")
        return done

    @Slot(str, result=bool)
    def musicRepeat(self, mode):
        if not self._feature_guard("music"):
            return False
        done = self.app_features.music.repeat(mode)
        if done:
            self._notify_app_data("music", "repeat")
        return done

    @Property("QVariantList", notify=appDataRefresh)
    def processList(self):
        diagnostics = self.app_features.diagnostics
        if not diagnostics.processes:
            diagnostics.refresh()
        return [
            {"id": p["id"], "label": p["name"], "value": f"{p['cpu']}%", "icon": "monitor", "action": "none"}
            for p in diagnostics.processes
        ]

    @Property("QVariantList", notify=appDataRefresh)
    def networkConnections(self):
        diagnostics = self.app_features.diagnostics
        if not diagnostics.connections:
            diagnostics.refresh()
        return [
            {"id": c["id"], "label": c["name"], "value": c["cpu"], "icon": "wifi", "action": "none"}
            for c in diagnostics.connections
        ]

    @Slot(result=bool)
    def refreshDiagnostics(self):
        if not self._feature_guard("processes", "network"):
            return False
        done = self.app_features.diagnostics.refresh()
        if done:
            self._notify_app_data("processes", "refresh")
        return done
