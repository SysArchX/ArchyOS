import json
import os
import pathlib
import platform
import random
import re
import subprocess
import time

from PySide6.QtCore import Property, QCoreApplication, QObject, QTimer, Signal, Slot

from .config import DATA_DIR, Config
from .fs import ShareServer, list_dir, make_dir, read_text, remove, rename
from .network import AUDIO_OUTPUTS, NetworkService
from .notes import NotesStore
from .security import hash_secret, verify_secret
from .shell import CommandRunner
from .system import SystemMonitor

APP_DIR = pathlib.Path(__file__).resolve().parent.parent
APPS_ROOT = APP_DIR / "apps"
ICONS_ROOT = APP_DIR / "icons"

# Baked 108x108 squircle icons (see packaging/build_icons.py).
APP_ICONS = {
    app_id: ICONS_ROOT / "generated" / f"{app_id}.png"
    for app_id in ("monitor", "files", "terminal", "wifi", "notes", "settings", "energy")
}

FALLBACK_APPS = [
    {"id": "monitor", "name": "Monitor", "icon": "monitor", "tint": "#0A84FF", "ram": 21, "source": "apps/Monitor.qml"},
    {"id": "files", "name": "Arquivos", "icon": "files", "tint": "#32ADE6", "ram": 14, "source": "apps/Files.qml"},
    {"id": "terminal", "name": "Terminal", "icon": "terminal", "tint": "#3A3A3C", "ram": 10, "source": "apps/Terminal.qml"},
    {"id": "wifi", "name": "Wi-Fi", "icon": "wifi", "tint": "#32ADE6", "ram": 16, "source": "apps/Wifi.qml"},
    {"id": "notes", "name": "Notas", "icon": "notes", "tint": "#FFD60A", "ram": 9, "source": "apps/Notes.qml"},
    {"id": "settings", "name": "Ajustes", "icon": "settings", "tint": "#8E8E93", "ram": 13, "source": "apps/Settings.qml"},
    {"id": "energy", "name": "Energia", "icon": "power", "tint": "#FF453A", "ram": 8, "source": "apps/Energia.qml"},
]


def _load_native_apps():
    """Read apps/*/manifest.json so the catalog lives with each app."""
    discovered = []
    for manifest in sorted(APPS_ROOT.glob("*/manifest.json")):
        try:
            meta = json.loads(manifest.read_text(encoding="utf-8"))
        except Exception:
            continue
        app_id = str(meta.get("id") or manifest.parent.name)
        discovered.append(
            {
                "id": app_id,
                "name": str(meta.get("name") or app_id.title()),
                "icon": str(meta.get("icon") or "grid"),
                "tint": str(meta.get("tint") or "#CBD2E0"),
                "ram": int(meta.get("ram") or 12),
                "source": str(meta.get("source") or f"apps/{manifest.parent.name}.qml"),
            }
        )
    return discovered or FALLBACK_APPS


APPS = _load_native_apps()
APP_RAM = {app["id"]: app["ram"] for app in APPS}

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


def _scan_desktop_apps():
    """Collect installed /usr/share/applications entries for the drawer."""
    found = []
    seen = set()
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
            found.append(
                {
                    "id": "ext:" + path.stem,
                    "name": name,
                    "icon": _desktop_icon(name + " " + data.get("Icon", ""), data.get("Categories", "")),
                    "tint": "#B9C4D4",
                    "external": True,
                    "exec": command,
                    "path": str(path),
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
    networksChanged = Signal()
    filesChanged = Signal()
    terminalChanged = Signal()
    notesChanged = Signal()
    sessionsChanged = Signal()
    launcherChanged = Signal()
    notificationsChanged = Signal()
    toastRequested = Signal(str)
    lockRequested = Signal()

    def __init__(self, config=None, parent=None):
        super().__init__(parent)
        self.cfg = config or Config()
        self.net = NetworkService()
        self.share = ShareServer()
        self.notes_store = NotesStore(DATA_DIR / "notes.json")

        self._external_apps = _scan_desktop_apps()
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
        self._pinned = [a for a in self.cfg.get("pinned", []) if self._valid_app(a)]
        # The iOS home screen lists every app: apps added after the config was
        # written (the Energia app) are appended instead of silently hidden.
        for app in APPS:
            if app["id"] not in self._pinned:
                self._pinned.append(app["id"])
        self._dock = [a for a in self.cfg.get("dock", []) if self._valid_app(a)]
        if not self._dock:
            self._dock = [a["id"] for a in APPS[:4]]
        self.cfg.set("pinned", self._pinned, persist=False)

        self._notifications = []
        self._notif_seq = 1
        self._notify("ArchyOS", "Sistema iniciado · iOS 18 Dark", "power")
        self._notify(
            "Rede",
            f"Conectado a {self.net.ssid} · {self.net.local_ip()}",
            "wifi",
        )

        self._monitor = SystemMonitor(self)
        self._monitor.sampled.connect(self._on_sample)
        self._monitor.start()

        self._clock_timer = QTimer(self)
        self._clock_timer.timeout.connect(self._tick)
        self._clock_timer.start(1000)
        self._tick()

        self.scanWifi()

    # ------------------------------------------------------------------
    # helpers
    @staticmethod
    def _valid_app(app_id):
        return any(a["id"] == app_id for a in APPS)

    def _notify(self, title, body, icon, app=""):
        entry = {
            "id": str(self._notif_seq),
            "title": title,
            "body": body,
            "icon": icon,
            "app": app,
            "time": time.strftime("%H:%M"),
        }
        self._notif_seq += 1
        self._notifications.insert(0, entry)
        del self._notifications[12:]
        self.notificationsChanged.emit()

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
        for session in self._sessions:
            base = APP_RAM.get(session["id"], 10)
            session["ram"] = max(4, int(base + random.uniform(-2.0, 3.0)))
        self.sessionsChanged.emit()
        self.statsChanged.emit()

    # ------------------------------------------------------------------
    # clock / identity
    @Property(str, notify=statsChanged)
    def clock(self):
        return self._clock

    @Property(int, notify=statsChanged)
    def seconds(self):
        return self._seconds

    @Property(str, notify=statsChanged)
    def dateStr(self):
        return self._date_short

    @Property(str, notify=statsChanged)
    def longDate(self):
        return self._date_long

    @Property(str, notify=statsChanged)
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
        return "ArchyOS 1.0 · Expressive"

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
        self._bt_devices = self.net.bluetooth_devices()
        self.statsChanged.emit()
        self.toastRequested.emit("Procurando dispositivos Bluetooth…")

    @Slot(str)
    def pairBt(self, name):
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

    @Slot(int)
    def setBrightness(self, value):
        self._brightness = max(10, min(100, int(value)))
        self.cfg.set("brightness", self._brightness, persist=False)
        self.statsChanged.emit()

    @Property(int, notify=statsChanged)
    def volume(self):
        return self._volume

    @Property(str, notify=statsChanged)
    def volumeText(self):
        return f"{self._volume}%"

    @Slot(int)
    def setVolume(self, value):
        self._volume = max(0, min(100, int(value)))
        self.cfg.set("volume", self._volume, persist=False)
        if os.name != "nt":
            for command in (
                f"pactl set-sink-volume @DEFAULT_SINK@ {self._volume}%",
                f"amixer -q sset Master {self._volume}%",
            ):
                try:
                    subprocess.run(
                        command, shell=True, timeout=4,
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
                    break
                except Exception:
                    continue
        self.statsChanged.emit()

    @Slot(str)
    def toggleFeature(self, name):
        name = (name or "").upper()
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
            self._eco = not self._eco
            self.cfg.set("eco", self._eco)
            self._notify(
                "Energia",
                "Modo economia ativo" if self._eco else "Desempenho equilibrado",
                "power",
            )
        self.statsChanged.emit()

    # ------------------------------------------------------------------
    # wifi app
    @Property("QVariantList", notify=networksChanged)
    def wifiNetworks(self):
        return self._wifi_networks

    @Slot()
    def scanWifi(self):
        try:
            self._wifi_networks = self.net.scan()
        except Exception:
            self._wifi_networks = []
        self.networksChanged.emit()

    @Slot(str, str)
    def connectWifi(self, ssid, password):
        if not ssid:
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
        if not self.share.running:
            return ""
        return f"http://{self.net.local_ip()}:{self.share.port}"

    @Property(str, notify=statsChanged)
    def sharePath(self):
        return self.share.path or ""

    @Slot()
    def refreshFiles(self):
        if not os.path.isdir(self._current_path):
            self._current_path = str(APP_DIR)
        self._files = list_dir(self._current_path)
        self.filesChanged.emit()

    @Slot(str)
    def openFolder(self, path):
        if path and os.path.isdir(path):
            self._current_path = os.path.abspath(path)
            self.refreshFiles()

    @Slot()
    def goUp(self):
        parent = self.parentPath
        if parent:
            self.openFolder(parent)

    @Slot(str)
    def makeDir(self, name):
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
        try:
            rename(path, new_name)
            self.refreshFiles()
            self.toastRequested.emit("Renomeado")
        except Exception as exc:
            self.toastRequested.emit(f"Erro: {exc}")

    @Slot(str)
    def deleteEntry(self, path):
        try:
            remove(path)
            self.refreshFiles()
            self.toastRequested.emit("Item excluído")
        except Exception as exc:
            self.toastRequested.emit(f"Erro: {exc}")

    @Slot(str, result=str)
    def readFile(self, path):
        return read_text(path)

    @Slot()
    def shareFolder(self):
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
        return note_id

    @Slot(int, str, int)
    def saveNote(self, note_id, body, color):
        if self.notes_store.update(note_id, body, color):
            self.notesChanged.emit()

    @Slot(int)
    def deleteNote(self, note_id):
        if self.notes_store.delete(note_id):
            self.notesChanged.emit()
            self.toastRequested.emit("Nota excluída")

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
        meta = next((a for a in APPS if a["id"] == app_id), None)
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
                "ram": APP_RAM.get(meta["id"], 12),
                "ts": int(time.time()),
            },
        )
        del self._sessions[6:]
        self.sessionsChanged.emit()

    @Slot(str)
    def closeApp(self, app_id):
        self._sessions = [s for s in self._sessions if s["id"] != app_id]
        self.sessionsChanged.emit()

    # ------------------------------------------------------------------
    # notifications
    @Property("QVariantList", notify=notificationsChanged)
    def notifications(self):
        return self._notifications

    @Slot(str)
    def showToast(self, message):
        self.toastRequested.emit(str(message))

    @Slot()
    def closeAllApps(self):
        self._sessions = []
        self.sessionsChanged.emit()

    @Slot(str)
    def dismissNotification(self, notif_id):
        self._notifications = [n for n in self._notifications if n["id"] != notif_id]
        self.notificationsChanged.emit()

    @Slot()
    def clearNotifications(self):
        self._notifications = []
        self.notificationsChanged.emit()

    # ------------------------------------------------------------------
    # launcher
    @Property("QVariantList", constant=True)
    def appsCatalog(self):
        return APPS

    @Property("QVariantList", notify=launcherChanged)
    def externalApps(self):
        return self._external_apps

    @Property("QVariantList", notify=launcherChanged)
    def allApps(self):
        return APPS + self._external_apps

    @Slot(str, result=str)
    def appSource(self, app_id):
        meta = next((a for a in APPS if a["id"] == app_id), None)
        return meta["source"] if meta else ""

    @Slot()
    def refreshExternalApps(self):
        self._external_apps = _scan_desktop_apps()
        self.launcherChanged.emit()
        self.toastRequested.emit(
            f"{len(self._external_apps)} apps do sistema encontrados"
        )

    @Slot(str)
    def launchExternal(self, app_id):
        meta = next((a for a in self._external_apps if a["id"] == app_id), None)
        if meta is None:
            return
        if os.name == "nt":
            self.toastRequested.emit(
                f"{meta['name']} abre no Arch Linux ARM via .desktop"
            )
            return
        try:
            subprocess.Popen(
                meta["exec"],
                shell=True,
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

    @Slot(int)
    def setGrid(self, cols):
        cols = max(3, min(5, int(cols)))
        self.cfg.set("grid_cols", cols)
        self.launcherChanged.emit()
        self.toastRequested.emit(f"Grade ajustada para {cols} colunas")

    @Slot(str)
    def togglePin(self, app_id):
        if not self._valid_app(app_id):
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
        if not self._valid_app(app_id):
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
        if 0 <= source < len(self._pinned) and 0 <= target < len(self._pinned):
            if source == target:
                return
            item = self._pinned.pop(source)
            self._pinned.insert(target, item)
            self.cfg.set("pinned", self._pinned)
            self.launcherChanged.emit()

    @Slot(str, result=str)
    def appIcon(self, app_id):
        """Absolute file URI for the squircle icon of a native app."""
        path = APP_ICONS.get(str(app_id))
        if path is not None and path.exists():
            return path.as_uri()
        return ""

    @Slot(str, result=str)
    def appMeta(self, app_id):
        meta = next((a for a in APPS if a["id"] == app_id), None)
        if not meta:
            return "{}"
        return (
            '{"id":"%s","name":"%s","icon":"%s","tint":"%s"}'
            % (meta["id"], meta["name"], meta["icon"], meta["tint"])
        )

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
        self._lock_enabled = bool(enabled)
        self.cfg.set("lock_enabled", self._lock_enabled)
        self.statsChanged.emit()
        self.toastRequested.emit(
            "Bloqueio por credencial ativado" if enabled else "Desbloqueio por gesto"
        )

    @Slot(str, str, result=bool)
    def setCredential(self, mode, secret):
        mode = "password" if str(mode) == "password" else "pin"
        secret = str(secret or "")
        if mode == "pin":
            if len(secret) != 4 or not secret.isdigit():
                self.toastRequested.emit("O PIN precisa de 4 dígitos")
                return False
        elif len(secret) < 4:
            self.toastRequested.emit("A senha precisa de ao menos 4 caracteres")
            return False

        self._lock_hash = hash_secret(secret)
        self._lock_mode = mode
        self._lock_enabled = True
        self.cfg.set("lock_hash", self._lock_hash)
        self.cfg.set("lock_mode", mode)
        self.cfg.set("lock_enabled", True)
        self.statsChanged.emit()
        self.toastRequested.emit("PIN atualizado" if mode == "pin" else "Senha atualizada")
        return True

    @Slot(str, result=bool)
    def verifyCredential(self, secret):
        return verify_secret(str(secret or ""), self._lock_hash)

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
        if action == "LOCK":
            self.lockRequested.emit()
        elif action == "EXIT":
            QTimer.singleShot(120, QCoreApplication.quit)
        elif os.name != "nt":
            if action == "REBOOT":
                os.system("systemctl reboot")
            elif action == "SHUTDOWN":
                os.system("systemctl poweroff")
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
