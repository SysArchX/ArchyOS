"""Threshold alerts evaluated on the system sample tick."""

from __future__ import annotations

import json
import pathlib
import secrets
import time

from .config import DATA_DIR
from .securefs import atomic_write_json, read_json

PATH = DATA_DIR / "alerts.json"
METRICS = {"temp", "cpu", "ram", "battery", "disk", "uptime"}
OPERATORS = {"above", "below"}
ICONS = {"temp": "thermometer", "cpu": "cpu", "ram": "memory", "battery": "battery", "disk": "files"}


def _number(value, default=0.0):
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


DEFAULT_RULES = [
    {
        "id": "default-temp",
        "name": "Temperatura elevada",
        "metric": "temp",
        "op": "above",
        "value": 75,
        "enabled": True,
        "last": 0,
    },
    {
        "id": "default-battery",
        "name": "Bateria baixa",
        "metric": "battery",
        "op": "below",
        "value": 15,
        "enabled": True,
        "last": 0,
    },
]


class AlertService:
    def __init__(self, path=PATH):
        self.path = pathlib.Path(path)
        self.rules = []
        self.message = ""
        raw, ok = read_json(self.path, None)
        if ok and isinstance(raw, list):
            self.rules = [rule for rule in (self._clean(item, keep_id=True) for item in raw[:100]) if rule]
        else:
            self.rules = [dict(rule) for rule in DEFAULT_RULES]
            self._save()

    @staticmethod
    def _clean(raw, keep_id=False):
        if not isinstance(raw, dict):
            return None
        metric = str(raw.get("metric", "")).lower()
        operator = str(raw.get("op", "above")).lower()
        if metric not in METRICS or operator not in OPERATORS:
            return None
        try:
            value = float(raw.get("value", 0))
        except (TypeError, ValueError):
            return None
        rule_id = str(raw.get("id", ""))[:80] if keep_id else secrets.token_hex(6)
        return {
            "id": rule_id or secrets.token_hex(6),
            "name": str(raw.get("name", f"{metric} {operator} {value:g}"))[:100],
            "metric": metric,
            "op": operator,
            "value": value,
            "enabled": bool(raw.get("enabled", True)),
            "last": _number(raw.get("last", 0), 0.0),
        }

    def _save(self):
        atomic_write_json(self.path, self.rules, 0o600)

    def all(self):
        return [dict(rule) for rule in self.rules]

    def set(self, payload):
        raw = payload if isinstance(payload, dict) else None
        if raw is None:
            try:
                raw = json.loads(str(payload or ""))
            except (ValueError, TypeError):
                raw = None
        rule = self._clean(raw or {})
        if rule is None:
            self.message = "Regra de alerta inválida"
            return False
        for index, existing in enumerate(self.rules):
            if existing["id"] == rule["id"]:
                self.rules[index] = rule
                break
        else:
            self.rules.insert(0, rule)
            del self.rules[100:]
        self._save()
        self.message = f"Alerta {rule['name']} salvo"
        return True

    def evaluate(self, snapshot=None):
        snapshot = snapshot or {}
        now = time.time()
        notices = []
        for rule in self.rules:
            if not rule["enabled"]:
                continue
            actual = _number(snapshot.get(rule["metric"]), 0.0)
            triggered = actual >= rule["value"] if rule["op"] == "above" else actual <= rule["value"]
            if not triggered or now - rule["last"] < 300:
                continue
            rule["last"] = now
            notices.append({
                "id": rule["id"],
                "title": rule["name"],
                "body": f"{rule['metric']} = {actual:.1f} · limite {rule['value']:g}",
                "icon": ICONS.get(rule["metric"], "notification"),
                "app": "monitor",
                "actions": ["dismiss"],
            })
        if notices:
            self._save()
        return notices
