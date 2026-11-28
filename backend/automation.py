"""Simple local automations: trigger -> action, with cooldown and persistence."""

from __future__ import annotations

import json
import pathlib
import secrets
import time

from .config import DATA_DIR
from .securefs import atomic_write_json, read_json

PATH = DATA_DIR / "automations.json"
TRIGGERS = {"temp", "cpu", "wifi", "time", "cloud"}
ACTIONS = {"notify", "profile", "open", "sync"}
OPERATORS = {"above", "below", "equals", "after", "before", "connected", "disconnected", "older"}
PROFILES = {"eco", "normal", "turbo"}


def _number(value, default=0.0):
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


class AutomationService:
    def __init__(self, path=PATH):
        self.path = pathlib.Path(path)
        self.rules = []
        self.message = ""
        raw, ok = read_json(self.path, None)
        if ok and isinstance(raw, list):
            for item in raw[:100]:
                rule = self._clean(item, keep_id=True)
                if rule:
                    self.rules.append(rule)

    @staticmethod
    def _clean(raw, keep_id=False):
        if not isinstance(raw, dict):
            return None
        trigger = raw.get("trigger") if isinstance(raw.get("trigger"), dict) else {}
        action = raw.get("action") if isinstance(raw.get("action"), dict) else {}
        trigger_type = str(trigger.get("type", "")).lower()
        action_type = str(action.get("type", "")).lower()
        if trigger_type not in TRIGGERS or action_type not in ACTIONS:
            return None
        operator = str(trigger.get("op", "above")).lower()
        if operator not in OPERATORS:
            operator = "above"
        value = trigger.get("value", 0)
        if action_type == "profile" and str(action.get("value", "")).lower() not in PROFILES:
            return None
        try:
            cooldown = max(30, min(86400, int(raw.get("cooldown", 900))))
        except (TypeError, ValueError):
            cooldown = 900
        rule_id = str(raw.get("id", ""))[:80] if keep_id else secrets.token_hex(6)
        if not rule_id:
            return None
        return {
            "id": rule_id,
            "name": str(raw.get("name", f"{trigger_type} → {action_type}"))[:100],
            "enabled": bool(raw.get("enabled", True)),
            "trigger": {"type": trigger_type, "op": operator, "value": value},
            "action": {"type": action_type, "value": str(action.get("value", ""))[:200]},
            "cooldown": cooldown,
            "last": _number(raw.get("last", 0), 0.0),
        }

    def _save(self):
        atomic_write_json(self.path, self.rules, 0o600)

    def all(self):
        return [dict(rule) for rule in self.rules]

    def add(self, payload):
        raw = payload if isinstance(payload, dict) else None
        if raw is None:
            try:
                raw = json.loads(str(payload or ""))
            except (ValueError, TypeError):
                raw = None
        rule = self._clean(raw or {})
        if rule is None:
            self.message = "Automação inválida"
            return False
        self.rules.insert(0, rule)
        del self.rules[100:]
        self._save()
        self.message = f"Automação {rule['name']} criada"
        return True

    def remove(self, rule_id):
        before = len(self.rules)
        self.rules = [rule for rule in self.rules if rule["id"] != str(rule_id)]
        if len(self.rules) == before:
            return False
        self._save()
        return True

    @staticmethod
    def _matches(rule, snapshot):
        trigger = rule["trigger"]
        kind = trigger["type"]
        operator = trigger["op"]
        value = trigger.get("value")
        if kind in ("temp", "cpu"):
            metric = _number(snapshot.get(kind), 0.0)
            threshold = _number(value, 0.0)
            return metric >= threshold if operator == "above" else metric <= threshold
        if kind == "wifi":
            connected = bool(snapshot.get("wifiOn", True)) and bool(snapshot.get("ssid"))
            if operator == "disconnected":
                return not connected
            return connected and (not str(value) or str(value) == str(snapshot.get("ssid", "")))
        if kind == "time":
            current = str(snapshot.get("clock", ""))[:5]
            target = str(value)[:5]
            if operator == "before":
                return bool(current) and current < target
            return bool(current) and current >= target
        if kind == "cloud":
            hours = _number(snapshot.get("cloudAgeHours"), 9999)
            return hours >= _number(value, 24)
        return False

    def evaluate(self, snapshot=None, force=False):
        """Return action descriptors whose rules matched and cooled down."""
        snapshot = snapshot or {}
        now = time.time()
        actions = []
        for rule in self.rules:
            if not rule["enabled"]:
                continue
            if not force and now - rule["last"] < rule["cooldown"]:
                continue
            if not self._matches(rule, snapshot):
                continue
            rule["last"] = now
            actions.append({
                "rule": rule["id"],
                "name": rule["name"],
                "type": rule["action"]["type"],
                "value": rule["action"]["value"],
            })
        if actions:
            self._save()
        return actions

    def evaluate_one(self, rule_id, snapshot=None, force=True):
        """Evaluate a single rule by id; return one action descriptor or None."""
        rule = next((item for item in self.rules if item["id"] == str(rule_id)), None)
        if rule is None or not rule["enabled"]:
            return None
        snapshot = snapshot or {}
        now = time.time()
        if not force and now - rule["last"] < rule["cooldown"]:
            return None
        if not self._matches(rule, snapshot):
            return None
        rule["last"] = now
        self._save()
        return {
            "rule": rule["id"],
            "name": rule["name"],
            "type": rule["action"]["type"],
            "value": rule["action"]["value"],
        }

    def status(self):
        return {"count": len(self.rules), "message": self.message}
