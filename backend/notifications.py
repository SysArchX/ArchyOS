"""Persisted notification queue with an allowlist of executable actions."""

from __future__ import annotations

import json
import pathlib
import time

from .config import DATA_DIR
from .securefs import atomic_write_json, read_json
from .store import BUILTIN_IDS

PATH = DATA_DIR / "notifications.json"
MAX_ITEMS = 40
ALLOWED_ACTIONS = {
    "open", "dismiss", "openApp", "closeApp", "focus",
    "sync", "backup", "scan", "clear", "settings", "applyUpdate",
}


def _json(value):
    if isinstance(value, dict):
        return value
    if isinstance(value, (str, bytes, bytearray)):
        try:
            parsed = json.loads(value)
            return parsed if isinstance(parsed, dict) else {}
        except (ValueError, TypeError, UnicodeError):
            return {}
    return {}


class NotificationService:
    """Queue that never executes an action itself; the Bridge does that."""

    def __init__(self, path=PATH):
        self.path = pathlib.Path(path)
        self.items = []
        self.seq = 1
        raw, ok = read_json(self.path, None)
        if ok and isinstance(raw, dict):
            for entry in raw.get("items", [])[:MAX_ITEMS]:
                clean = self._clean(entry, str(entry.get("id", "")) if isinstance(entry, dict) else "")
                if clean:
                    self.items.append(clean)
            try:
                self.seq = max(1, int(raw.get("seq", 1)))
            except (TypeError, ValueError):
                self.seq = 1

    def _save(self):
        atomic_write_json(self.path, {"seq": self.seq, "items": self.items}, 0o600)

    @staticmethod
    def _clean(raw, notif_id=None):
        if not isinstance(raw, dict):
            return None
        actions = []
        for action in (raw.get("actions") or [])[:8]:
            if isinstance(action, str):
                name, target = action, ""
            elif isinstance(action, dict):
                name = str(action.get("id", action.get("action", "")))
                target = str(action.get("target", ""))[:200]
            else:
                continue
            if name not in ALLOWED_ACTIONS:
                continue
            if name == "openApp" and target and (not BUILTIN_IDS or "/" in target or "\\" in target):
                continue
            actions.append({"id": name, "target": target})
        if not actions and raw.get("action") in ALLOWED_ACTIONS:
            actions = [{"id": str(raw["action"]), "target": str(raw.get("target", ""))[:200]}]
        return {
            "id": str(notif_id or raw.get("id") or "")[:80],
            "title": str(raw.get("title", "ArchyOS"))[:120],
            "body": str(raw.get("body", ""))[:500],
            "icon": str(raw.get("icon", "app"))[:40],
            "app": str(raw.get("app", ""))[:60],
            "time": str(raw.get("time", time.strftime("%H:%M")))[:20],
            "actions": actions,
        }

    def post(self, payload):
        raw = _json(payload)
        notif_id = str(raw.get("id") or f"n{self.seq}")
        entry = self._clean(raw, notif_id)
        if entry is None:
            return None
        entry["id"] = notif_id[:80]
        self.seq += 1
        self.items.insert(0, entry)
        del self.items[MAX_ITEMS:]
        self._save()
        return dict(entry)

    def all(self):
        return [dict(item) for item in self.items]

    def get(self, notif_id):
        return next((item for item in self.items if item["id"] == str(notif_id)), None)

    def dismiss(self, notif_id):
        before = len(self.items)
        self.items = [item for item in self.items if item["id"] != str(notif_id)]
        if len(self.items) == before:
            return False
        self._save()
        return True

    def clear(self):
        self.items = []
        self._save()
        return True

    def action(self, notif_id, action):
        """Validate the requested action and return a descriptor for the Bridge."""
        entry = self.get(notif_id)
        if entry is None:
            return None
        name = str(action or "")
        if name not in ALLOWED_ACTIONS:
            return None
        match = next((item for item in entry["actions"] if item["id"] == name), None)
        if match is None:
            return None
        return {
            "id": entry["id"],
            "action": name,
            "target": match["target"] or entry["app"],
            "app": entry["app"],
            "title": entry["title"],
        }
