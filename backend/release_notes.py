"""Release notes from git history and the local screenshot catalog."""

from __future__ import annotations

import pathlib
import re
import subprocess
import time

from .config import APP_DIR, DATA_DIR
from .securefs import atomic_write_text, read_json, valid_filename

NOTES_PATH = DATA_DIR / "release-notes.md"
SHOT_DIR = DATA_DIR / "screenshots"
INDEX_PATH = SHOT_DIR / "index.json"
HASH_RE = re.compile(r"^[0-9a-f]{7,40}$")


class ReleaseNotesService:
    def __init__(self):
        self.text = ""
        self.message = ""
        raw, ok = read_json(INDEX_PATH, None)
        self.index = raw if ok and isinstance(raw, list) else []

    def generate(self):
        """Return (ok, markdown). Uses `git log` since the last tag."""
        try:
            tag = subprocess.run(
                ["git", "-C", str(APP_DIR), "describe", "--tags", "--abbrev=0"],
                capture_output=True, text=True, timeout=12, check=False,
            )
            latest = tag.stdout.strip() if tag.returncode == 0 else ""
            if HASH_RE.fullmatch(latest):
                latest = ""
            argv = ["git", "-C", str(APP_DIR), "log"]
            argv.append(f"{latest}..HEAD" if latest else "-20")
            argv.append("--pretty=format:%h%x1f%s%x1f%ad")
            argv.append("--date=short")
            log = subprocess.run(
                argv, capture_output=True, text=True, timeout=20, check=False,
            )
            if log.returncode != 0:
                raise RuntimeError((log.stderr or "git log falhou").strip()[:120])
            commits = []
            for line in (log.stdout or "").splitlines():
                parts = line.split("\x1f")
                if len(parts) < 2:
                    continue
                sha = parts[0].strip()
                if not HASH_RE.fullmatch(sha):
                    continue
                commits.append((sha, parts[1].strip()[:160], parts[2].strip()[:20] if len(parts) > 2 else ""))
            lines = [
                "# Notas de versão · ArchyOS",
                "",
                f"Gerado em {time.strftime('%d/%m/%Y %H:%M:%S')}",
                "",
                f"Base: {latest or 'últimos 20 commits'}",
                "",
            ]
            if not commits:
                lines.append("Nenhum commit novo desde a última versão marcada.")
            for sha, subject, date in commits:
                lines.append(f"- `{sha}` **{subject}**" + (f" · {date}" if date else ""))
            text = "\n".join(lines) + "\n"
            atomic_write_text(NOTES_PATH, text, 0o600)
            self.text = text
            self.message = f"{len(commits)} commits desde {latest or 'início'}"
            return True, text
        except Exception as exc:
            self.message = str(exc)[:160]
            return False, self.message

    def load(self):
        try:
            self.text = NOTES_PATH.read_text(encoding="utf-8")[:200_000]
        except (OSError, UnicodeError):
            self.text = ""
        return self.text

    def screenshots(self):
        SHOT_DIR.mkdir(parents=True, exist_ok=True)
        rows = []
        for item in self.index[:60]:
            if not isinstance(item, dict):
                continue
            name = str(item.get("name", ""))[:120]
            path = SHOT_DIR / valid_filename(name + ".png") if valid_filename(name + ".png") else None
            rows.append({
                "id": str(item.get("id", name))[:80],
                "name": name,
                "path": str(path) if path else "",
                "url": path.as_uri() if path and path.exists() else "",
                "ready": bool(path and path.exists()),
                "ts": int(item.get("ts", 0) or 0),
            })
        for path in sorted(SHOT_DIR.glob("*.png"))[:60]:
            if any(row["path"] == str(path) for row in rows):
                continue
            rows.append({
                "id": path.stem[:80],
                "name": path.stem[:120],
                "path": str(path),
                "url": path.as_uri(),
                "ready": True,
                "ts": int(path.stat().st_mtime),
            })
        return rows

    def take_screenshot(self, name):
        label = str(name or "").strip()[:120]
        if not valid_filename(label):
            self.message = "Nome de screenshot invalido"
            return False, ""
        SHOT_DIR.mkdir(parents=True, exist_ok=True)
        entry = {
            "id": label,
            "name": label,
            "ts": int(time.time()),
        }
        self.index = [item for item in self.index if not (isinstance(item, dict) and item.get("name") == label)]
        self.index.insert(0, entry)
        del self.index[60:]
        try:
            atomic_write_text(INDEX_PATH, __import__("json").dumps(self.index, ensure_ascii=False, indent=2) + "\n", 0o600)
        except OSError:
            pass
        target = SHOT_DIR / f"{label}.png"
        self.message = "Screenshot registrado"
        return True, str(target)

    def save_screenshot(self, name, data_url):
        prefix = "data:image/png;base64,"
        raw = str(data_url or "")
        if not raw.startswith(prefix):
            return False
        import base64
        import binascii

        try:
            image = base64.b64decode(raw[len(prefix):].strip(), validate=True)
        except (ValueError, binascii.Error):
            return False
        if not image.startswith(b"\x89PNG\r\n\x1a\n") or len(image) > 8 * 1024 * 1024:
            return False
        ok, target = self.take_screenshot(name)
        if not ok:
            return False
        from .securefs import atomic_write_bytes

        try:
            atomic_write_bytes(pathlib.Path(target), image, 0o600)
            return True
        except OSError:
            return False
