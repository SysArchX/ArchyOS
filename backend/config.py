import json
import pathlib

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
    "pinned": ["monitor", "files", "terminal", "wifi", "notes", "settings"],
    "dock": ["terminal", "files", "notes", "settings"],
    "brightness": 88,
    "wifi": True,
    "bt": False,
    "ssh": False,
    "hotspot": False,
    "eco": False,
    "audio_output": "Alto-falante",
}


class Config:
    """Small JSON backed settings store."""

    def __init__(self, path=CONFIG_PATH):
        self.path = pathlib.Path(path)
        self.data = json.loads(json.dumps(DEFAULTS))
        self.load()

    def load(self):
        try:
            raw = json.loads(self.path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                for key, value in raw.items():
                    self.data[key] = value
        except Exception:
            pass

    def save(self):
        try:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            self.path.write_text(
                json.dumps(self.data, indent=2, ensure_ascii=False), encoding="utf-8"
            )
        except Exception:
            pass

    def get(self, key, default=None):
        return self.data.get(key, default)

    def set(self, key, value, persist=True):
        self.data[key] = value
        if persist:
            self.save()
