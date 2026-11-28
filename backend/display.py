"""Backlight control through sysfs, with persistence and a flexfb quirk.

The UI keeps its own 0..100 percentage.  This module maps that percentage to
the first usable ``/sys/class/backlight/*`` device, writes ``brightness`` when
possible and mirrors the value in Config so it survives a reboot.  Some
framebuffer drivers (notably flexfb) expose an inverted scale; those are
detected by name and the raw value is reversed.
"""

from __future__ import annotations

import os
import pathlib

from .config import Config

BACKLIGHT_ROOT = pathlib.Path("/sys/class/backlight")


def _number(path, default=0):
    try:
        return int(path.read_text(encoding="ascii").strip() or default)
    except (OSError, ValueError):
        return default


class DisplayService:
    def __init__(self, config: Config | None = None, value=88):
        self.cfg = config or Config()
        self.value = self._clean(value)
        self.device = ""
        self.max_value = 100
        self.inverted = False
        self.message = ""
        self._detect()

    @staticmethod
    def _clean(value):
        try:
            return max(0, min(100, int(value)))
        except (TypeError, ValueError):
            return 88

    def _detect(self):
        if os.name == "nt" or not BACKLIGHT_ROOT.is_dir():
            return
        candidates = []
        try:
            entries = sorted(BACKLIGHT_ROOT.iterdir())
        except OSError:
            return
        for entry in entries:
            brightness = entry / "brightness"
            if not brightness.exists():
                continue
            maximum = _number(entry / "max_brightness", 100) or 100
            candidates.append((entry.name, entry, max(1, maximum)))
        # Prefer a real backlight over the synthetic "bl" device when both
        # exist (common on the Pi with a flexfb panel).
        candidates.sort(key=lambda item: (item[0] == "bl", item[0]))
        if not candidates:
            return
        name, path, maximum = candidates[0]
        self.device = name
        self.max_value = maximum
        self.inverted = "flexfb" in name.lower()

    def devices(self):
        result = []
        if os.name == "nt" or not BACKLIGHT_ROOT.is_dir():
            return result
        try:
            entries = sorted(BACKLIGHT_ROOT.iterdir())
        except OSError:
            return result
        for entry in entries:
            brightness = entry / "brightness"
            if brightness.exists():
                result.append({
                    "name": entry.name,
                    "path": str(brightness),
                    "value": _number(brightness),
                    "max": _number(entry / "max_brightness", 100),
                })
        return result

    def status(self):
        return {
            "value": self.value,
            "device": self.device,
            "max": self.max_value,
            "inverted": self.inverted,
            "message": self.message,
            "simulated": os.name == "nt" or not self.device,
        }

    def set(self, value):
        self.value = self._clean(value)
        self.cfg.set("brightness", self.value)
        raw = round(self.value * self.max_value / 100)
        if self.inverted:
            raw = self.max_value - raw
        raw = max(0, min(self.max_value, raw))
        if not self.device:
            self.message = "Brilho simulado (sem sysfs backlight)"
            return True
        target = BACKLIGHT_ROOT / self.device / "brightness"
        try:
            target.write_text(f"{raw}\n", encoding="ascii")
            self.message = f"{self.device}: {raw}/{self.max_value}"
            return True
        except OSError as exc:
            self.message = f"sysfs indisponível: {exc.__class__.__name__}"
            return False
