"""Google Keep style notes persisted as JSON, with atomic writes."""

from __future__ import annotations

import pathlib
import time

from .securefs import atomic_write_json, read_json


HISTORY_LIMIT = 10


class NotesStore:
    def __init__(self, path):
        self.path = pathlib.Path(path)
        self.history_path = self.path.with_name("notes-history.json")
        self.notes = []
        self.history = {}
        self._load()
        self._load_history()

    @staticmethod
    def _note_id(value, fallback=0):
        try:
            return max(0, int(value))
        except (TypeError, ValueError):
            return fallback

    @staticmethod
    def _clean(note):
        if not isinstance(note, dict):
            return None
        try:
            color = max(0, min(5, int(note.get("color", 0))))
        except (TypeError, ValueError):
            color = 0
        return {
            "id": NotesStore._note_id(note.get("id")),
            "title": str(note.get("title", "Nota"))[:120],
            "body": str(note.get("body", ""))[:200_000],
            "color": color,
            "ts": NotesStore._note_id(note.get("ts"), int(time.time())),
        }

    def _load(self):
        raw, ok = read_json(self.path, None)
        if ok and isinstance(raw, list):
            cleaned = [self._clean(item) for item in raw[:500]]
            self.notes = [item for item in cleaned if item and item["id"]]
            if self.notes:
                return
        self.notes = [
            {
                "id": 1,
                "title": "ArchyOS",
                "body": "Bem-vindo ao ArchyOS no Raspberry Pi 3B+.\n"
                "Arraste de cima para baixo para abrir a central de controle.",
                "color": 0,
                "ts": int(time.time()) - 520,
            },
            {
                "id": 2,
                "title": "Servidor HTTP",
                "body": "Compartilhe pastas do Arquivos via Wi-Fi\n"
                "e abra o endereço no celular ou notebook.",
                "color": 1,
                "ts": int(time.time()) - 260,
            },
        ]
        self._save()

    def _save(self):
        try:
            atomic_write_json(self.path, self.notes, mode=0o600)
        except OSError:
            pass

    # ------------------------------------------------------------------
    # version history
    def _load_history(self):
        raw, ok = read_json(self.history_path, None)
        if not ok or not isinstance(raw, dict):
            return
        for key, versions in raw.items():
            cleaned = []
            for item in versions[:HISTORY_LIMIT] if isinstance(versions, list) else []:
                if not isinstance(item, dict):
                    continue
                cleaned.append({
                    "body": str(item.get("body", ""))[:200_000],
                    "color": self._note_id(item.get("color", 0)),
                    "title": str(item.get("title", "Nota"))[:120],
                    "ts": self._note_id(item.get("ts"), int(time.time())),
                })
            if cleaned:
                self.history[str(key)] = cleaned

    def _save_history(self):
        try:
            atomic_write_json(self.history_path, self.history, mode=0o600)
        except OSError:
            pass

    @staticmethod
    def _snapshot(note):
        return {
            "body": str(note.get("body", ""))[:200_000],
            "color": int(note.get("color", 0) or 0),
            "title": str(note.get("title", "Nota"))[:120],
            "ts": int(note.get("ts", 0) or int(time.time())),
        }

    def history_of(self, note_id):
        key = str(self._note_id(note_id, -1))
        result = []
        for index, version in enumerate(reversed(self.history.get(key, []))):
            row = dict(version)
            row["index"] = index
            row["label"] = time.strftime("%d/%m %H:%M", time.localtime(version["ts"]))
            result.append(row)
        return result

    def restore_version(self, note_id, index):
        versions = list(reversed(self.history.get(str(self._note_id(note_id, -1)), [])))
        try:
            position = int(index)
        except (TypeError, ValueError):
            return False
        if position < 0 or position >= len(versions):
            return False
        note = next(
            (item for item in self.notes
             if self._note_id(item.get("id"), -1) == self._note_id(note_id, -1)),
            None,
        )
        if note is None:
            return False
        version = versions[position]
        note["body"] = version["body"]
        note["color"] = max(0, min(5, version["color"]))
        note["title"] = version["title"]
        note["ts"] = int(time.time())
        self._save()
        return True

    def all(self):
        return sorted(self.notes, key=lambda n: n.get("ts", 0), reverse=True)

    def add(self, body="", color=0, title="Nota"):
        note_id = max([self._note_id(n.get("id")) for n in self.notes] + [0]) + 1
        note = {
            "id": note_id,
            "title": str(title)[:120],
            "body": str(body)[:200_000],
            "color": max(0, min(5, self._note_id(color))),
            "ts": int(time.time()),
        }
        self.notes.append(note)
        self._save()
        return note_id

    def update(self, note_id, body, color):
        for note in self.notes:
            if self._note_id(note.get("id"), -1) == self._note_id(note_id, -1):
                body = str(body)[:200_000]
                if body != note.get("body", ""):
                    key = str(note["id"])
                    versions = self.history.setdefault(key, [])
                    if not versions or versions[-1].get("body") != note.get("body"):
                        versions.append(self._snapshot(note))
                        del versions[:-HISTORY_LIMIT]
                        self._save_history()
                note["body"] = body
                note["color"] = max(0, min(5, self._note_id(color)))
                first = (note["body"].strip().splitlines() or ["Nota"])[0]
                note["title"] = first[:34] if first else "Nota"
                note["ts"] = int(time.time())
                self._save()
                return True
        return False

    def delete(self, note_id):
        before = len(self.notes)
        self.notes = [
            n for n in self.notes
            if self._note_id(n.get("id"), -1) != self._note_id(note_id, -1)
        ]
        if len(self.notes) != before:
            self._save()
            self.history.pop(str(self._note_id(note_id, -1)), None)
            self._save_history()
            return True
        return False
