"""Passive stylus gestures for resistive XPT2046 panels.

These screens have **no pen button**: every interaction comes from contact
coordinates and timing.  The UI recognizes ``doubleTap``, ``longPress``,
``drag``, ``edgeSwipe`` and ``tap`` and forwards them to
``sys.penGesture(...)``.  A physical button is supported only as an optional,
externally wired GPIO line configured by ``penButtonGpio`` in config.json; it
is never assumed to be the pen barrel button.
"""

from __future__ import annotations

import math
import os
import pathlib

from .config import Config

GESTURES = {
    "doubleTap": "Voltar",
    "longPress": "Selecionar",
    "drag": "Desenhar",
    "edgeSwipe": "Voltar",
    "tap": "Selecionar",
}

ALIASES = {
    "doubletap": "doubleTap", "double_tap": "doubleTap", "duplo": "doubleTap",
    "longpress": "longPress", "long_press": "longPress", "press": "longPress",
    "drag": "drag", "arrastar": "drag", "swipe": "drag",
    "edgeswipe": "edgeSwipe", "edge_swipe": "edgeSwipe", "borda": "edgeSwipe",
    "tap": "tap", "toque": "tap", "click": "tap",
}

ACTIONS = {
    "doubleTap": "goBack",
    "edgeSwipe": "goBack",
    "longPress": "toggleSelection",
    "tap": "toggleSelection",
    "drag": "openDrawing",
}

GPIO_ROOT = pathlib.Path("/sys/class/gpio")


class PenService:
    """Translate passive pen strokes into named, safe actions."""

    def __init__(self, config: Config | None = None):
        self.cfg = config or Config()
        self.enabled = bool(self.cfg.get("pen_gestures", False))
        self.width = 800
        self.height = 480
        self.button_pin = self._read_pin(self.cfg.get("penButtonGpio", None))
        self.button_available = bool(self.button_pin) and os.name != "nt" and GPIO_ROOT.is_dir()
        self.message = ""
        self.last = {}

    @staticmethod
    def _read_pin(value):
        try:
            pin = int(value)
        except (TypeError, ValueError):
            return 0
        return pin if 1 <= pin <= 256 else 0

    def set_enabled(self, value):
        self.enabled = bool(value)
        self.cfg.set("pen_gestures", self.enabled)
        self.message = "Gestos com caneta passiva ativados" if self.enabled else "Gestos com caneta passiva desativados"
        return self.enabled

    def _coordinates(self, x1, y1, x2, y2):
        try:
            start_x, start_y = float(x1), float(y1)
            end_x, end_y = float(x2), float(y2)
        except (TypeError, ValueError):
            return None
        if not all(math.isfinite(value) for value in (start_x, start_y, end_x, end_y)):
            return None
        return start_x, start_y, end_x, end_y

    def recognize(self, name, x1, y1, x2, y2):
        key = str(name or "").strip().lower().replace("-", "_").replace(" ", "_")
        gesture = ALIASES.get(key, "")
        if not gesture:
            return ""
        coords = self._coordinates(x1, y1, x2, y2)
        if coords is None:
            return ""
        start_x, start_y, end_x, end_y = coords
        distance = math.hypot(end_x - start_x, end_y - start_y)
        if gesture in ("tap", "doubleTap", "longPress") and distance > 20:
            return ""
        if gesture == "drag" and distance < 10:
            return ""
        if gesture == "edgeSwipe":
            edge = min(start_x, start_y, self.width - start_x, self.height - start_y)
            if distance < 40 or edge > max(48, self.width * 0.08):
                return ""
        return gesture

    def gesture(self, name, x1, y1, x2, y2):
        if not self.enabled:
            self.message = "Gestos com caneta desativados"
            return {}
        gesture = self.recognize(name, x1, y1, x2, y2)
        if not gesture:
            self.message = "Gesto de caneta não reconhecido"
            return {}
        self.last = {
            "name": gesture,
            "label": GESTURES[gesture],
            "action": ACTIONS[gesture],
            "x1": x1, "y1": y1, "x2": x2, "y2": y2,
            "button": False,
        }
        self.message = f"Gesto de caneta: {GESTURES[gesture]}"
        return dict(self.last)

    def external_button(self):
        """Read the optional GPIO button (outside the pen), if configured."""
        if not self.button_available:
            return False
        value_path = GPIO_ROOT / f"gpio{self.button_pin}" / "value"
        try:
            return value_path.read_text(encoding="ascii").strip() == "1"
        except OSError:
            return False

    def poll_button(self):
        """Return a goBack descriptor when the optional GPIO button is pressed."""
        if not self.enabled or not self.external_button():
            return {}
        self.last = {
            "name": "externalButton",
            "label": "Botão GPIO externo",
            "action": "goBack",
            "button": True,
        }
        self.message = "Botão externo pressionado"
        return dict(self.last)

    def status(self):
        return {
            "enabled": self.enabled,
            "gestures": GESTURES,
            "last": dict(self.last),
            "buttonAvailable": self.button_available,
            "buttonGpio": self.button_pin,
            "message": self.message,
        }
