"""Local widget data used by the Home screen when the feature flag is on."""

from __future__ import annotations

import json
import os
import pathlib
import time

from .config import DATA_DIR
from .securefs import read_json

TASKS_PATH = DATA_DIR / "tasks.json"
WEATHER_PATH = DATA_DIR / "weather.json"


class WidgetService:
    """Build a compact list of offline widgets from the current snapshot."""

    def __init__(self, config=None):
        self.cfg = config
        self.enabled = True
        self.message = ""

    @staticmethod
    def _number(value, default=0):
        try:
            return float(value)
        except (TypeError, ValueError):
            return default

    def _tasks(self):
        raw, ok = read_json(TASKS_PATH, None)
        if ok and isinstance(raw, list):
            return [str(item)[:100] for item in raw[:5] if str(item).strip()]
        return []

    def _weather(self):
        raw, ok = read_json(WEATHER_PATH, None)
        if ok and isinstance(raw, dict):
            return {
                "text": str(raw.get("text", "—"))[:80],
                "temp": str(raw.get("temp", "—"))[:16],
                "updated": str(raw.get("updated", ""))[:40],
            }
        return {"text": "Sem previsão salva", "temp": "—", "updated": ""}

    def data(self, snapshot=None):
        snapshot = snapshot or {}
        now = time.localtime()
        cpu = self._number(snapshot.get("cpu"), 0.0)
        ram = self._number(snapshot.get("ramPct"), 0.0)
        battery = self._number(snapshot.get("battery"), -1)
        weather = self._weather()
        items = [
            {
                "id": "clock",
                "kind": "clock",
                "title": "Relógio",
                "value": time.strftime("%H:%M", now),
                "detail": time.strftime("%A, %d/%m", now),
            },
            {
                "id": "cpu",
                "kind": "meter",
                "title": "CPU",
                "value": f"{cpu:.0f}%",
                "detail": f"{self._number(snapshot.get('temp'), 0):.0f}°C",
            },
            {
                "id": "memory",
                "kind": "meter",
                "title": "Memória",
                "value": f"{ram:.0f}%",
                "detail": str(snapshot.get("ramText", ""))[:80],
            },
            {
                "id": "weather",
                "kind": "weather",
                "title": "Clima (offline)",
                "value": weather["temp"],
                "detail": weather["text"],
            },
            {
                "id": "battery",
                "kind": "meter",
                "title": "Bateria",
                "value": "—" if battery < 0 else f"{int(battery)}%",
                "detail": "carregando" if snapshot.get("charging") else "em bateria",
            },
        ]
        tasks = self._tasks()
        items.append({
            "id": "tasks",
            "kind": "list",
            "title": "Próximas tarefas",
            "value": str(len(tasks)),
            "detail": " · ".join(tasks) or "Sem tarefas salvas",
            "items": tasks,
        })
        return items
