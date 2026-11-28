"""Small ring buffer of system events with filtering and Markdown export."""

from __future__ import annotations

import json
import pathlib
import time

from .config import DATA_DIR
from .securefs import atomic_write_text

PATH = DATA_DIR / "logs.json"
EXPORT_DIR = DATA_DIR / "logs"
LEVELS = {"debug", "info", "warn", "error"}
MAX_ENTRIES = 500
ORDER = {"debug": 0, "info": 1, "warn": 2, "error": 3}


def _clean_level(value):
    level = str(value or "info").lower()
    return level if level in LEVELS else "info"


class LogService:
    def __init__(self, path=PATH):
        self.path = pathlib.Path(path)
        self.entries = []
        try:
            payload = json.loads(self.path.read_text(encoding="utf-8"))
            if isinstance(payload, list):
                for item in payload[-MAX_ENTRIES:]:
                    if isinstance(item, dict):
                        self.entries.append(self._clean(item))
        except (OSError, ValueError, UnicodeError):
            pass

    @staticmethod
    def _clean(raw):
        try:
            stamp = float(raw.get("ts", time.time()))
        except (TypeError, ValueError):
            stamp = time.time()
        return {
            "ts": stamp,
            "time": time.strftime("%H:%M:%S", time.localtime(stamp)),
            "level": _clean_level(raw.get("level")),
            "app": str(raw.get("app", "sys"))[:60],
            "message": str(raw.get("message", ""))[:500],
        }

    def _save(self):
        try:
            atomic_write_text(self.path, json.dumps(self.entries, ensure_ascii=False), 0o600)
        except OSError:
            pass

    def record(self, message, level="info", app="sys"):
        text = str(message or "").strip()
        if not text:
            return
        self.entries.append(self._clean({"level": level, "app": app, "message": text}))
        del self.entries[:-MAX_ENTRIES]
        self._save()

    def query(self, filter_json=None):
        filters = {}
        if isinstance(filter_json, dict):
            filters = filter_json
        else:
            try:
                parsed = json.loads(str(filter_json or ""))
                if isinstance(parsed, dict):
                    filters = parsed
            except (ValueError, TypeError):
                pass
        level = str(filters.get("level", "")).lower()
        app = str(filters.get("app", "")).lower()
        text = str(filters.get("text", "")).lower()
        try:
            limit = max(1, min(500, int(filters.get("limit", 100))))
        except (TypeError, ValueError):
            limit = 100
        minimum = ORDER.get(level, -1)
        result = []
        for entry in reversed(self.entries):
            if minimum >= 0 and ORDER[entry["level"]] < minimum:
                continue
            if app and app not in entry["app"].lower():
                continue
            if text and text not in entry["message"].lower():
                continue
            result.append(dict(entry))
            if len(result) >= limit:
                break
        return result

    def export(self):
        lines = ["# ArchyOS · log do sistema", "", f"Exportado em {time.strftime('%d/%m/%Y %H:%M:%S')}", ""]
        for entry in self.query({"limit": 500}):
            lines.append(f"- `{entry['time']}` **{entry['level'].upper()}** [{entry['app']}] {entry['message']}")
        EXPORT_DIR.mkdir(parents=True, exist_ok=True)
        target = EXPORT_DIR / f"log-{time.strftime('%Y%m%d-%H%M%S')}.md"
        try:
            atomic_write_text(target, "\n".join(lines) + "\n", 0o600)
            return str(target)
        except OSError:
            return ""
