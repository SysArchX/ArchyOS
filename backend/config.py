"""Small JSON backed settings store with defensive loading and atomic writes."""

from __future__ import annotations

import pathlib
import re
import shutil
import time

from .securefs import atomic_write_json, read_json, valid_app_id

APP_DIR = pathlib.Path(__file__).resolve().parent.parent
DATA_DIR = APP_DIR / "data"
CONFIG_PATH = DATA_DIR / "config.json"

DEFAULTS = {
    "theme": 0,
    "wallpaper": {"kind": "gradient", "value": "0"},
    "lock_enabled": False,
    "lock_mode": "pin",
    "lock_hash": "",
    "grid_cols": 4,
    "pinned": ["monitor", "store", "energy"],
    "dock": ["files", "terminal", "notes", "settings"],
    "brightness": 88,
    "volume": 70,
    "wifi": True,
    "bt": False,
    "ssh": False,
    "hotspot": False,
    "hotspot_password": "",
    "eco": False,
    "audio_output": "Alto-falante",
    "store_url": "http://163.176.170.31:8090",
    "cloud_host": "163.176.170.31",
    "cloud_user": "lazaro",
    "cloud_remote": "~/ArchyCloudBackup",
    "cloud_ssh_key": "",
    "cloud_known_hosts": "",
    "cloud_passphrase": "",
    "cloud_auto": False,
    "cloud_auto_day": "",
    "cloud_retain": 7,
}

_BOOL_KEYS = {
    "lock_enabled", "wifi", "bt", "ssh", "hotspot", "eco", "cloud_auto",
}
_INT_RANGES = {
    "theme": (0, 1000),
    "grid_cols": (3, 5),
    "brightness": (0, 100),
    "volume": (0, 100),
    "cloud_retain": (1, 30),
}
_HOST_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,252}$")
_USER_RE = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$")


def _clean(key, value):
    """Coerce known settings to safe types; leave unknown keys untouched."""
    if key in _BOOL_KEYS:
        return bool(value)
    if key in _INT_RANGES:
        low, high = _INT_RANGES[key]
        try:
            return max(low, min(high, int(value)))
        except (TypeError, ValueError):
            return DEFAULTS[key]
    if key == "wallpaper":
        if not isinstance(value, dict):
            return dict(DEFAULTS["wallpaper"])
        kind = "image" if value.get("kind") == "image" else "gradient"
        raw = str(value.get("value", "0"))
        return {"kind": kind, "value": raw[:240]}
    if key in ("pinned", "dock"):
        if not isinstance(value, list):
            return list(DEFAULTS[key])
        cleaned = [str(item) for item in value if valid_app_id(item)]
        return list(dict.fromkeys(cleaned))[:12]
    if key in ("lock_mode",):
        return value if value in ("pin", "password") else "pin"
    if key in ("lock_hash", "audio_output", "cloud_ssh_key", "cloud_passphrase"):
        return str(value or "")[:512]
    if key == "hotspot_password":
        raw = str(value or "")
        return raw if 8 <= len(raw) <= 63 and raw.isprintable() else ""
    if key == "cloud_host":
        raw = str(value or "")
        return raw if _HOST_RE.fullmatch(raw) else str(DEFAULTS["cloud_host"])
    if key == "cloud_user":
        raw = str(value or "")
        return raw if _USER_RE.fullmatch(raw) else str(DEFAULTS["cloud_user"])
    if key == "cloud_remote":
        raw = str(value or "")
        return raw[:240] if raw and raw.isprintable() else str(DEFAULTS["cloud_remote"])
    if key == "cloud_known_hosts":
        return str(value or "")[:16384]
    if key == "store_url":
        raw = str(value or "")
        if raw.startswith(("http://", "https://")) and len(raw) <= 256:
            return raw.rstrip("/")
        return str(DEFAULTS["store_url"])
    if key == "cloud_auto_day":
        return str(value or "")[:10]
    return value


class Config:
    """JSON-backed settings with safe defaults for corrupt or partial files."""

    def __init__(self, path=CONFIG_PATH):
        self.path = pathlib.Path(path)
        self.data = {key: _clean(key, value) for key, value in DEFAULTS.items()}
        self.load()

    def load(self):
        raw, ok = read_json(self.path, None)
        if not ok and self.path.exists():
            # Keep a copy for diagnosis instead of silently losing user data.
            try:
                backup = self.path.with_name(
                    f"{self.path.name}.corrupt-{int(time.time())}"
                )
                shutil.copy2(self.path, backup)
            except OSError:
                pass
        if not isinstance(raw, dict):
            return
        for key, value in raw.items():
            if isinstance(key, str):
                self.data[key] = _clean(key, value)

    def save(self):
        try:
            atomic_write_json(self.path, self.data, mode=0o600)
        except OSError:
            pass

    def get(self, key, default=None):
        return self.data.get(key, default)

    def set(self, key, value, persist=True):
        self.data[key] = _clean(str(key), value)
        if persist:
            self.save()
