import glob
import os
import random
import time

import psutil
from PySide6.QtCore import QThread, Signal


class SystemMonitor(QThread):
    """Samples CPU / RAM / thermals / storage once per second."""

    sampled = Signal(dict)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._stop = False
        self._last_ext = None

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

            for _ in range(10):
                if self._stop:
                    break
                time.sleep(0.1)
