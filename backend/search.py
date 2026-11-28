"""Local Spotlight-style index over apps, notes, files, settings and commands."""

from __future__ import annotations

import os
import pathlib
import re
import unicodedata

from .config import APP_DIR, DATA_DIR
from .securefs import safe_path

MAX_ITEMS = 600
MAX_RESULTS = 20


def _fold(text):
    normalized = unicodedata.normalize("NFKD", str(text or ""))
    return "".join(char for char in normalized if not unicodedata.combining(char)).lower()


class SearchService:
    """Small in-memory index; rebuilt lazily when invalidated."""

    def __init__(self, config=None, apps=None, notes=None):
        self.cfg = config
        self.apps = apps or []
        self.notes = notes or []
        self._items = []
        self._dirty = True

    def invalidate(self):
        self._dirty = True

    def _add(self, item_id, label, kind, target, keywords=""):
        label = str(label or "").strip()
        if not label:
            return
        blob = _fold(label + " " + str(keywords or ""))
        self._items.append({
            "id": str(item_id)[:80],
            "label": label[:120],
            "kind": kind,
            "target": str(target)[:400],
            "blob": blob,
        })

    def _scan_files(self):
        roots = [DATA_DIR, APP_DIR / "apps"]
        home = pathlib.Path.home()
        if home.exists():
            roots.append(home)
        seen = set()
        for root in roots:
            try:
                base = root.resolve()
            except OSError:
                continue
            for path in base.rglob("*"):
                if len(seen) >= 180:
                    return
                try:
                    if not path.is_file() or path.is_symlink():
                        continue
                    relative = path.relative_to(base).as_posix()
                except (OSError, ValueError):
                    continue
                if any(part.startswith((".git", "__pycache__", ".cache")) for part in relative.split("/")):
                    continue
                if relative not in seen:
                    seen.add(relative)
                    self._add(f"file:{relative}", path.name, "arquivo", str(path), relative)

    def rebuild(self):
        self._items = []
        for app in self.apps:
            meta = app if isinstance(app, dict) else {}
            app_id = str(meta.get("id", ""))
            if not app_id:
                continue
            self._add(
                f"app:{app_id}", meta.get("name", app_id), "app", app_id,
                " ".join(str(meta.get(key, "")) for key in ("category", "description", "comment")),
            )
        for note in self.notes:
            note_id = note.get("id", "") if isinstance(note, dict) else ""
            title = note.get("title", "Nota") if isinstance(note, dict) else "Nota"
            body = note.get("body", "") if isinstance(note, dict) else ""
            self._add(f"note:{note_id}", title or "Nota", "nota", str(note_id), body[:400])
        if self.cfg is not None:
            for key in sorted(getattr(self.cfg, "data", {})):
                if any(secret in key for secret in ("hash", "secret", "key", "pin", "pass")):
                    continue
                self._add(f"config:{key}", key.replace("_", " "), "ajuste", key)
        self._scan_files()
        commands = {
            "monitor": "Monitor de sistema",
            "files": "Arquivos",
            "wifi": "Wi-Fi",
            "notes": "Notas",
            "settings": "Ajustes",
            "store": "ArchyOS Store",
            "terminal": "Terminal",
        }
        for command, label in commands.items():
            self._add(f"cmd:{command}", label, "comando", command, command)
        self._dirty = False
        return len(self._items)

    def query(self, text):
        needle = _fold(str(text or "")).strip()
        if not needle:
            return []
        if self._dirty:
            self.rebuild()
        ranked = []
        words = needle.split()
        for item in self._items[:MAX_ITEMS]:
            blob = item["blob"]
            label = _fold(item["label"])
            score = 0
            for index, word in enumerate(words):
                if label.startswith(word):
                    score += 60 - 3 * index
                elif word in label:
                    score += 42 - 3 * index
                elif word in blob:
                    score += 22 - 2 * index
                else:
                    score = -1
                    break
            if score < 0:
                continue
            score += {"app": 12, "nota": 8, "comando": 6, "ajuste": 3}.get(item["kind"], 0)
            ranked.append((score, item["label"], item))
        ranked.sort(key=lambda entry: (-entry[0], entry[1].lower()))
        return [
            {key: item[key] for key in ("id", "label", "kind", "target")}
            for _score, _label, item in ranked[:MAX_RESULTS]
        ]
