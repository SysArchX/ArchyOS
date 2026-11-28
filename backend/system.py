import glob
import os
import random
import re
import subprocess
import time

import psutil
from PySide6.QtCore import QThread, Signal

from .config import DATA_DIR, Config
from .securefs import UnsafeInput, atomic_write_json, read_json, safe_subpath


class SystemMonitor(QThread):
    """Samples CPU / RAM / thermals / storage once per second."""

    sampled = Signal(dict)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._stop = False
        self._last_ext = None
        self._interval = 1.0

    def set_interval(self, seconds):
        """Sampling period; eco mode falls back to one sample every 2 seconds."""
        try:
            self._interval = max(0.5, min(5.0, float(seconds)))
        except (TypeError, ValueError):
            self._interval = 1.0

    def stop(self):
        self._stop = True
        self.wait(1200)

    # ------------------------------------------------------------------
    @staticmethod
    def _read_temp():
        for zone in ("/sys/class/thermal/thermal_zone0/temp",):
            try:
                with open(zone, "r", encoding="ascii") as handle:
                    return round(int(handle.read().strip()) / 1000.0, 1)
            except Exception:
                continue
        return None

    @staticmethod
    def _external_mount():
        if os.name == "nt":
            for part in psutil.disk_partitions(all=False):
                if "removable" in part.opts.lower() or part.fstype.lower() in (
                    "fat32",
                    "exfat",
                    "vfat",
                ):
                    return part.device, part.mountpoint
            return None
        candidates = []
        for base in ("/media", "/run/media", "/mnt"):
            candidates += glob.glob(base + "/*") + glob.glob(base + "/*/*")
        for path in candidates:
            try:
                if os.path.ismount(path):
                    return os.path.basename(path.rstrip("/")) or path, path
            except Exception:
                continue
        return None

    @staticmethod
    def _storage(name, mount):
        try:
            usage = psutil.disk_usage(mount)
            total_gb = usage.total / (1024 ** 3)
            used_gb = usage.used / (1024 ** 3)
            return {
                "name": name,
                "mount": mount,
                "pct": round(usage.percent, 1),
                "used": round(used_gb, 1),
                "total": round(total_gb, 1),
                "text": f"{used_gb:.1f} / {total_gb:.1f} GB",
                "free": round(max(0.0, total_gb - used_gb), 1),
            }
        except Exception:
            return {
                "name": name,
                "mount": mount,
                "pct": 0.0,
                "used": 0.0,
                "total": 0.0,
                "text": "indisponível",
                "free": 0.0,
            }

    # ------------------------------------------------------------------
    def run(self):
        psutil.cpu_percent(interval=None)
        while not self._stop:
            data = {}
            try:
                cpu = float(psutil.cpu_percent(interval=None))
            except Exception:
                cpu = 0.0
            data["cpu"] = round(cpu, 1)
            memory = psutil.virtual_memory()
            data["ramPct"] = round(memory.percent, 1)
            data["ramText"] = (
                f"{memory.used // (1024 ** 2)} / {max(1, memory.total // (1024 ** 2))} MB"
            )

            temp = self._read_temp()
            if temp is None:
                base = 41.0 + cpu * 0.28
                temp = round(min(84.0, max(36.0, base + random.uniform(-0.7, 0.7))), 1)
            data["temp"] = temp

            root_name = "Cartão SD" if os.name != "nt" else "Disco do sistema"
            storages = [self._storage(root_name, "C:\\" if os.name == "nt" else "/")]

            ext = self._external_mount()
            if ext:
                label, mount = ext
                storages.append(self._storage(f"USB · {label}", mount))
            data["storages"] = storages
            data["extPresent"] = ext is not None

            try:
                data["uptime"] = int(time.time() - psutil.boot_time())
            except Exception:
                data["uptime"] = 0

            battery = None
            try:
                battery = psutil.sensors_battery()
            except Exception:
                battery = None
            if battery is not None:
                data["battery"] = int(battery.percent)
                data["charging"] = bool(battery.power_plugged)
            else:
                data["battery"] = 87
                data["charging"] = True

            self.sampled.emit(data)

            steps = max(1, int(round(self._interval / 0.1)))
            for _ in range(steps):
                if self._stop:
                    break
                time.sleep(0.1)


# ----------------------------------------------------------------------
# system features used by Settings (items 81-83)
SYSTEM_STATE = DATA_DIR / "system"
FIRMWARE_SCRIPT = "display-firmware.sh"


def _system_state(name, default):
    """Read a small JSON state file; corrupt files fall back to defaults."""
    try:
        value, ok = read_json(safe_subpath(SYSTEM_STATE, f"{name}.json"), None)
    except UnsafeInput:
        ok = False
        value = None
    if not ok or not isinstance(value, dict):
        return dict(default)
    return value


def _save_system_state(name, value):
    try:
        atomic_write_json(safe_subpath(SYSTEM_STATE, f"{name}.json"), value)
        return True
    except (OSError, UnsafeInput, TypeError, ValueError):
        return False


class DisplayFirmwareService:
    """Display firmware state with an offscreen simulation by default.

    A real flash only runs when the caller enables ``live`` and an allowlisted
    helper script exists under data/system/.  It is always executed via argv.
    """

    DEFAULT = {
        "version": "1.0.0",
        "available": "1.1.0",
        "state": "estável",
        "flashes": 0,
        "lastFlash": "",
        "live": False,
    }

    def __init__(self):
        self.data = _system_state("display-firmware", self.DEFAULT)
        for key, value in self.DEFAULT.items():
            if key == "live":
                self.data[key] = bool(self.data.get(key, False))
            elif key == "flashes":
                try:
                    self.data[key] = max(0, int(self.data.get(key) or 0))
                except (TypeError, ValueError):
                    self.data[key] = 0
            elif not isinstance(self.data.get(key), str) or not self.data[key]:
                self.data[key] = value

    def info(self):
        return {
            "version": str(self.data["version"]),
            "available": str(self.data["available"]),
            "state": str(self.data["state"]),
            "flashes": int(self.data["flashes"]),
            "lastFlash": str(self.data["lastFlash"]),
            "mode": "real" if (self.data["live"] and self._script()) else "simulado",
        }

    def _script(self):
        try:
            path = safe_subpath(SYSTEM_STATE, FIRMWARE_SCRIPT)
        except UnsafeInput:
            return None
        return path if path.is_file() else None

    def flash(self):
        script = self._script() if self.data["live"] else None
        if script is not None:
            try:
                result = subprocess.run(
                    [str(script)], capture_output=True, text=True, timeout=120, check=False
                )
                if result.returncode != 0:
                    self.data["state"] = "falha"
                    _save_system_state("display-firmware", self.data)
                    return False
            except (OSError, subprocess.SubprocessError):
                self.data["state"] = "falha"
                _save_system_state("display-firmware", self.data)
                return False
        self.data["version"] = str(self.data["available"])
        self.data["state"] = "atualizado"
        self.data["flashes"] = int(self.data["flashes"]) + 1
        self.data["lastFlash"] = time.strftime("%d/%m %H:%M")
        return _save_system_state("display-firmware", self.data)


class FontService:
    """Font inventory and persisted system font selection."""

    BASE = (
        "Segoe UI",
        "Inter",
        "Arial",
        "SF Pro Text",
        "Noto Sans",
        "Roboto",
        "DejaVu Sans",
        "Monospace",
    )
    NAME_RE = re.compile(r"^[A-Za-z][A-Za-z0-9 _-]{1,59}$")

    def __init__(self, config: Config):
        self._cfg = config
        current = str(config.get("font_family") or self.BASE[0])
        self._current = current if self.NAME_RE.fullmatch(current) else self.BASE[0]

    def fonts(self):
        families = list(self.BASE)
        try:
            from PySide6.QtGui import QFontDatabase

            installed = [str(name) for name in QFontDatabase.families()]
            for name in installed:
                if self.NAME_RE.fullmatch(name) and name not in families:
                    families.append(name)
        except Exception:
            pass
        if self._current not in families:
            families.insert(0, self._current)
        return families[:80]

    @property
    def current(self):
        return self._current

    def set_font(self, name):
        name = str(name or "").strip()
        if not self.NAME_RE.fullmatch(name) or name not in self.fonts():
            return False
        self._current = name
        self._cfg.set("font_family", name)
        return True


class AutoThemeService:
    """Day/night palette switch persisted under data/system/."""

    DEFAULT = {"enabled": False, "day": 1, "night": 0, "startHour": 7, "endHour": 18}

    def __init__(self):
        self.data = _system_state("auto-theme", self.DEFAULT)
        self.data["enabled"] = bool(self.data.get("enabled", False))
        for key in ("day", "night"):
            try:
                self.data[key] = max(0, min(1000, int(self.data.get(key, self.DEFAULT[key]))))
            except (TypeError, ValueError):
                self.data[key] = self.DEFAULT[key]
        for key in ("startHour", "endHour"):
            try:
                self.data[key] = max(0, min(23, int(self.data.get(key, self.DEFAULT[key]))))
            except (TypeError, ValueError):
                self.data[key] = self.DEFAULT[key]

    @property
    def enabled(self):
        return bool(self.data["enabled"])

    def info(self):
        return dict(self.data)

    def set_enabled(self, enabled):
        self.data["enabled"] = bool(enabled)
        return _save_system_state("auto-theme", self.data)

    def apply(self, now=None):
        """Return the palette index for the current hour, or None when off."""
        if not self.enabled:
            return None
        hour = time.localtime().tm_hour if now is None else int(now)
        start, end = int(self.data["startHour"]), int(self.data["endHour"])
        daytime = (
            start <= hour < end
            if start < end
            else hour >= start or hour < end
        )
        return int(self.data["day"] if daytime else self.data["night"])
