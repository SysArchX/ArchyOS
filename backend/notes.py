import json
import pathlib
import time


class NotesStore:
    """Google Keep style notes persisted as JSON."""

    def __init__(self, path):
        self.path = pathlib.Path(path)
        self.notes = []
        self._load()

    def _load(self):
        try:
            raw = json.loads(self.path.read_text(encoding="utf-8"))
            if isinstance(raw, list):
                self.notes = [n for n in raw if isinstance(n, dict)]
                return
        except Exception:
            pass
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
            self.path.parent.mkdir(parents=True, exist_ok=True)
            self.path.write_text(
                json.dumps(self.notes, indent=2, ensure_ascii=False), encoding="utf-8"
            )
        except Exception:
            pass

    def all(self):
        return sorted(self.notes, key=lambda n: n.get("ts", 0), reverse=True)

    def add(self, body="", color=0, title="Nota"):
        note_id = max([int(n.get("id", 0)) for n in self.notes] + [0]) + 1
        note = {
            "id": note_id,
            "title": title,
            "body": body,
            "color": int(color),
            "ts": int(time.time()),
        }
        self.notes.append(note)
        self._save()
        return note_id

    def update(self, note_id, body, color):
        for note in self.notes:
            if int(note.get("id", -1)) == int(note_id):
                note["body"] = body
                note["color"] = int(color)
                first = (body.strip().splitlines() or ["Nota"])[0]
                note["title"] = first[:34] if first else "Nota"
                note["ts"] = int(time.time())
                self._save()
                return True
        return False

    def delete(self, note_id):
        before = len(self.notes)
        self.notes = [n for n in self.notes if int(n.get("id", -1)) != int(note_id)]
        if len(self.notes) != before:
            self._save()
            return True
        return False
