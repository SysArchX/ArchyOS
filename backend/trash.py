"""ArchyOS Trash used by Arquivos: moves entries instead of deleting them.

Metadata lives in ``data/trash/index.json`` and the entries themselves in
``data/trash/<id>``.  Nothing is removed permanently until ``empty()`` is
called explicitly, and every path is re-validated against the File app roots.
"""

from __future__ import annotations

import os
import pathlib
import secrets
import shutil
import time

from .config import DATA_DIR
from .fs import allowed_roots, ensure_allowed, human_size
from .securefs import atomic_write_json, read_json, valid_filename

TRASH_DIR = DATA_DIR / "trash"
INDEX_PATH = TRASH_DIR / "index.json"


class TrashService:
    def __init__(self, root=TRASH_DIR):
        self.root = pathlib.Path(root)
        self.index_path = self.root / "index.json"
        self.items = []
        self.message = ""
        self.root.mkdir(parents=True, exist_ok=True)
        raw, ok = read_json(self.index_path, None)
        if ok and isinstance(raw, list):
            for entry in raw[:200]:
                if isinstance(entry, dict) and str(entry.get("id", "")):
                    self.items.append(self._clean(entry))

    @staticmethod
    def _clean(entry):
        return {
            "id": str(entry.get("id", ""))[:80],
            "name": str(entry.get("name", "item"))[:180],
            "original": str(entry.get("original", ""))[:1000],
            "path": str(entry.get("path", ""))[:1000],
            "isDir": bool(entry.get("isDir", False)),
            "bytes": int(entry.get("bytes", 0) or 0),
            "ts": int(entry.get("ts", 0) or 0),
        }

    def _save(self):
        atomic_write_json(self.index_path, self.items, 0o600)

    def list(self):
        result = []
        for item in self.items:
            row = dict(item)
            row["size"] = "PASTA" if item["isDir"] else human_size(item["bytes"])
            row["date"] = time.strftime("%d/%m %H:%M", time.localtime(item["ts"]))
            row["exists"] = pathlib.Path(item["path"]).exists()
            result.append(row)
        return result

    def _inside_trash(self, target):
        return target == self.root.resolve() or self.root.resolve() in target.parents

    def move(self, path):
        try:
            source = ensure_allowed(str(path or ""))
        except Exception as exc:
            self.message = str(exc)[:160]
            return False
        if not source.exists() or source.is_symlink():
            self.message = "Item indisponível"
            return False
        if self._inside_trash(source):
            self.message = "O item já está na lixeira"
            return False
        roots = [root.resolve() for root in allowed_roots()]
        if source in roots or source.parent == source:
            self.message = "Raiz não pode ser movida para a lixeira"
            return False
        entry_id = secrets.token_hex(8)
        safe_name = valid_filename(source.name) or "item"
        candidate = self.root / f"{entry_id}-{safe_name}"
        try:
            is_dir = source.is_dir()
            size = 0 if is_dir else source.stat().st_size
            shutil.move(str(source), str(candidate))
        except OSError as exc:
            self.message = f"Falha ao mover: {exc.__class__.__name__}"
            return False
        self.items.insert(0, {
            "id": entry_id,
            "name": source.name[:180],
            "original": str(source),
            "path": str(candidate),
            "isDir": is_dir,
            "bytes": max(0, size),
            "ts": int(time.time()),
        })
        del self.items[200:]
        self._save()
        self.message = f"{source.name} movido para a lixeira"
        return True

    def _destination(self, item, original):
        parent = pathlib.Path(original).parent
        try:
            parent = ensure_allowed(str(parent))
        except Exception:
            parent = ensure_allowed(str(DATA_DIR))
        parent.mkdir(parents=True, exist_ok=True)
        destination = parent / item["name"]
        if not destination.exists():
            return destination
        stem, suffix = os.path.splitext(item["name"])
        for index in range(2, 100):
            alternative = parent / f"{stem} ({index}){suffix}"
            if not alternative.exists():
                return alternative
        return None

    def restore(self, entry_id):
        item = next((entry for entry in self.items if entry["id"] == str(entry_id)), None)
        if item is None:
            self.message = "Item não encontrado na lixeira"
            return False
        source = pathlib.Path(item["path"])
        if self._inside_trash(source) and source.exists():
            try:
                source = ensure_allowed(str(source))
            except Exception as exc:
                self.message = str(exc)[:160]
                return False
            destination = self._destination(item, item["original"])
            if destination is None:
                self.message = "Destino ocupado"
                return False
            try:
                shutil.move(str(source), str(destination))
            except OSError as exc:
                self.message = f"Falha ao restaurar: {exc.__class__.__name__}"
                return False
        self.items = [entry for entry in self.items if entry["id"] != item["id"]]
        self._save()
        self.message = f"{item['name']} restaurado"
        return True

    def empty(self):
        failed = 0
        for item in list(self.items):
            target = pathlib.Path(item["path"])
            if not self._inside_trash(target):
                continue
            try:
                if target.is_dir() and not target.is_symlink():
                    shutil.rmtree(target)
                elif target.exists():
                    target.unlink()
            except OSError:
                failed += 1
        if failed:
            self.items = [item for item in self.items
                          if pathlib.Path(item["path"]).exists() and self._inside_trash(pathlib.Path(item["path"]))]
            self.message = f"{failed} item(ns) não puderam ser esvaziados"
            self._save()
            return False
        self.items = []
        self._save()
        self.message = "Lixeira esvaziada"
        return True
