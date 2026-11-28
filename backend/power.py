"""Power profiles shared by the Bridge, monitor sampling and Settings."""

from __future__ import annotations

from .config import Config

PROFILES = {
    "eco": {"label": "Economia", "interval": 2.5, "samples": 24},
    "normal": {"label": "Equilibrado", "interval": 1.0, "samples": 48},
    "turbo": {"label": "Desempenho", "interval": 0.6, "samples": 48},
}


class PowerService:
    def __init__(self, config: Config | None = None):
        self.cfg = config or Config()
        raw = str(self.cfg.get("power_profile", "") or "").lower()
        if raw not in PROFILES:
            raw = "eco" if self.cfg.get("eco", False) else "normal"
        self.profile = raw
        self.message = ""

    def set(self, name):
        value = str(name or "").strip().lower()
        if value not in PROFILES:
            self.message = f"Perfil invalido: {value[:30]}"
            return False
        self.profile = value
        self.cfg.set("power_profile", value)
        self.cfg.set("eco", value == "eco")
        self.message = f"Perfil de energia: {PROFILES[value]['label']}"
        return True

    def interval(self):
        return float(PROFILES[self.profile]["interval"])

    def status(self):
        data = dict(PROFILES[self.profile])
        data.update({"profile": self.profile, "message": self.message, "available": list(PROFILES)})
        return data
