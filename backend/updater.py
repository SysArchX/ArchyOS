"""Explicit A/B system updater for ArchyOS.

Nothing in this module runs on its own: a release must be prepared, then
committed, then (optionally) rolled back by an explicit Bridge call.  On Linux
the helper /usr/local/bin/archyos-system-update is invoked with a plain argv
list for every stage; on the simulator the same state machine is kept in
data/updates so the UI can be exercised without an image build.
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import re
import subprocess
import urllib.parse
import urllib.request

from .config import DATA_DIR
from .manifest import clean_version
from .securefs import atomic_write_json, read_json
from .uiupdater import version_newer

UPDATE_SCRIPT = pathlib.Path("/usr/local/bin/archyos-system-update")
UPDATE_DIR = DATA_DIR / "updates"
SLOT_DIR = DATA_DIR / "release"
SLOT_PATH = SLOT_DIR / "slot.json"
PENDING_PATH = UPDATE_DIR / "pending.bin"
STAGING_PATH = UPDATE_DIR / ".pending.part"
STATE_PATH = UPDATE_DIR / "state.json"
RELEASE_CONFIG_PATH = pathlib.Path(__file__).resolve().parent.parent / "packaging" / "release-config.json"
DEFAULT_MANIFEST_URL = (
    "https://github.com/SysArchX/ArchyOS/releases/latest/download/"
    "ArchyOS-1.1.0.img.xz.update.json"
)
MAX_MANIFEST_BYTES = 64 * 1024

STATES = frozenset({"idle", "available", "ready", "applying", "success", "failed"})
MAX_PAYLOAD_BYTES = 512 * 1024 * 1024
SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
RELEASED_RE = re.compile(r"^\d{4}-\d{2}-\d{2}(?:[T ][0-9:+Z-]{1,20})?$")


def empty_info() -> dict:
    return {
        "version": "",
        "released": "",
        "sha256": "",
        "changelog": "",
        "size": 0,
    }


def validate_release(raw: object) -> dict:
    """Validate one release manifest, returning its normalised fields."""
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except (TypeError, ValueError) as exc:
            raise ValueError("manifest JSON invalido") from exc
    if not isinstance(raw, dict):
        raise ValueError("manifest de release invalido")

    version = clean_version(raw.get("version"), strict=True)
    if not version:
        raise ValueError("versao do release invalida")

    digest = str(raw.get("sha256") or "").strip()
    if not SHA256_RE.fullmatch(digest):
        raise ValueError("sha256 do release invalido")

    url = str(raw.get("url") or "").strip()
    parsed = urllib.parse.urlparse(url)
    if len(url) > 512 or parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ValueError("url do release invalida")

    try:
        size = int(raw.get("size"))
    except (TypeError, ValueError) as exc:
        raise ValueError("tamanho do release invalido") from exc
    if size < 0 or size > MAX_PAYLOAD_BYTES:
        raise ValueError("tamanho do release fora do limite")

    released = str(raw.get("released") or "").strip()[:40]
    if not released or not RELEASED_RE.fullmatch(released):
        raise ValueError("data do release invalida")

    changelog = raw.get("changelog")
    if not isinstance(changelog, str) or len(changelog) > 4000:
        raise ValueError("changelog do release invalido")

    return {
        "version": version,
        "sha256": digest.lower(),
        "url": url,
        "size": size,
        "released": released,
        "changelog": changelog,
    }


def _default_slots() -> dict:
    return {"current": "A", "previous": "B", "version": ""}


class UpdateManager:
    """Small state machine around a signed release payload and two slots."""

    def __init__(self, config=None):
        self.cfg = config
        self.state = "idle"
        self.info = empty_info()
        self.error = ""
        self.available = False
        self.target_slot = ""
        self._release = None
        UPDATE_DIR.mkdir(parents=True, exist_ok=True)
        SLOT_DIR.mkdir(parents=True, exist_ok=True)
        self._slots = self._load_slots()
        self._load_state()

    # ------------------------------------------------------------------
    def _load_state(self):
        """Restore only the bookmark; an interrupted commit becomes failed."""
        raw, ok = read_json(STATE_PATH, None)
        if not ok or not isinstance(raw, dict):
            return
        state = str(raw.get("state") or "")
        if state not in STATES:
            return
        self.state = "failed" if state == "applying" else state
        info = raw.get("info")
        if isinstance(info, dict):
            merged = empty_info()
            for key in merged:
                value = info.get(key)
                if key == "size":
                    try:
                        value = int(value)
                    except (TypeError, ValueError):
                        value = 0
                if isinstance(value, str) or key == "size":
                    merged[key] = value
            self.info = merged
        target = str(raw.get("target_slot") or "").upper()
        self.target_slot = target if target in ("A", "B") else ""
        self.error = str(raw.get("error") or "")[:200]

    def _persist(self):
        try:
            atomic_write_json(
                STATE_PATH,
                {
                    "state": self.state,
                    "info": self.info,
                    "target_slot": self.target_slot,
                    "error": self.error,
                },
            )
        except OSError:
            pass

    def _load_slots(self) -> dict:
        raw, ok = read_json(SLOT_PATH, None)
        if ok and isinstance(raw, dict):
            current = str(raw.get("current") or "").upper()
            previous = str(raw.get("previous") or "").upper()
            if current in ("A", "B") and previous in ("A", "B") and current != previous:
                return {
                    "current": current,
                    "previous": previous,
                    "version": str(raw.get("version") or "")[:32],
                }
        slots = _default_slots()
        atomic_write_json(SLOT_PATH, slots)
        return slots

    def _save_slots(self):
        atomic_write_json(SLOT_PATH, self._slots)

    def slots(self) -> dict:
        return dict(self._slots)

    def _set_state(self, state: str):
        self.state = state if state in STATES else "failed"
        self._persist()

    def _run_script(self, action: str, *args: object) -> tuple[bool, str]:
        """Call the allowlisted helper with argv, or simulate when absent."""
        if os.name == "nt" or not UPDATE_SCRIPT.is_file():
            return True, "simulado"
        argv = [str(UPDATE_SCRIPT), action] + [str(item) for item in args]
        try:
            result = subprocess.run(
                argv,
                timeout=600,
                check=False,
                capture_output=True,
                text=True,
                errors="replace",
            )
        except Exception as exc:
            return False, str(exc)[:160]
        if result.returncode == 0:
            return True, ""
        detail = (result.stderr or result.stdout or "").strip()[-160:]
        return False, detail or f"script retornou {result.returncode}"

    def _download(self, url: str, digest: str, size: int) -> None:
        request = urllib.request.Request(url, headers={"User-Agent": "ArchyOS-Updater/1"})
        hasher = hashlib.sha256()
        total = 0
        with urllib.request.urlopen(request, timeout=45) as response, STAGING_PATH.open("wb") as out:
            declared = int(response.headers.get("Content-Length") or 0)
            if declared > MAX_PAYLOAD_BYTES:
                raise ValueError("release muito grande")
            while True:
                block = response.read(128 * 1024)
                if not block:
                    break
                total += len(block)
                if total > MAX_PAYLOAD_BYTES:
                    raise ValueError("release excede o limite")
                out.write(block)
                hasher.update(block)
        if total == 0:
            raise ValueError("release vazio")
        if size and total != size:
            raise ValueError("tamanho do release nao confere")
        if hasher.hexdigest().lower() != digest:
            raise ValueError("sha256 do release nao confere")
        STAGING_PATH.replace(PENDING_PATH)

    # ------------------------------------------------------------------
    def _manifest_url(self) -> str:
        """Manifest used by the single ArchyOS Update button."""
        sources = []
        if self.cfg is not None:
            sources.append(self.cfg)
        raw, ok = read_json(RELEASE_CONFIG_PATH, None)
        if ok and isinstance(raw, dict):
            sources.append(raw)
        for source in sources:
            for key in ("systemUpdateManifestUrl", "updateManifestUrl"):
                value = str(source.get(key) or "").strip()
                if value.startswith(("http://", "https://")) and len(value) <= 512:
                    return value
        return DEFAULT_MANIFEST_URL

    def current_version(self) -> str:
        """Version stamped into the running image, not the pending release."""
        value = ""
        if self.cfg is not None:
            value = str(self.cfg.get("systemVersion", "") or "")
        if not value:
            value = str(self._slots.get("version") or "")
        if os.name != "nt":
            try:
                for line in pathlib.Path("/etc/archyos-release").read_text(
                    encoding="utf-8", errors="replace"
                ).splitlines():
                    if line.startswith("ARCHYOS_VERSION="):
                        value = line.split("=", 1)[1].strip()
                        break
            except OSError:
                pass
        return clean_version(value, strict=True)

    def check(self) -> bool:
        """Fetch the system manifest; populate info only for a newer release.

        This is intentionally separate from ``prepare``: checking never writes
        a payload and never applies anything.
        """
        self.error = ""
        self.info = empty_info()
        self.available = False
        try:
            url = self._manifest_url()
            request = urllib.request.Request(url, headers={"User-Agent": "ArchyOS-Updater/1"})
            with urllib.request.urlopen(request, timeout=20) as response:
                raw = response.read(MAX_MANIFEST_BYTES + 1)
            if len(raw) > MAX_MANIFEST_BYTES:
                raise ValueError("manifesto de sistema muito grande")
            release = validate_release(json.loads(raw))
        except Exception as exc:
            self.error = str(exc)[:200]
            return False
        if not version_newer(release["version"], self.current_version()):
            return False
        self.info = {key: release[key] for key in empty_info()}
        self._release = release
        self.available = True
        return True

    def prepare_available(self) -> bool:
        """Stage the release already discovered by check(); never applies it."""
        if not self.available or not self._release:
            self.error = "nenhum release disponível"
            return False
        return self.prepare(self._release)

    # ------------------------------------------------------------------
    def prepare(self, manifest_json: object) -> bool:
        """Validate, download and verify a release; never install it yet."""
        self.error = ""
        try:
            release = validate_release(manifest_json)
        except ValueError as exc:
            self.error = str(exc)
            self._set_state("failed")
            return False

        self.info = {key: release[key] for key in empty_info()}
        self._set_state("available")
        try:
            self._download(release["url"], release["sha256"], release["size"])
        except Exception as exc:
            self.error = str(exc)[:160]
            self._set_state("failed")
            return False

        target = "B" if self._slots["current"] == "A" else "A"
        ok, detail = self._run_script(
            "prepare", str(PENDING_PATH), target, release["version"], release["sha256"]
        )
        if not ok:
            self.error = detail
            self._set_state("failed")
            return False
        self.target_slot = target
        self._set_state("ready")
        return True

    def discard(self) -> bool:
        """Forget a staged release without touching the applied slot."""
        self.error = ""
        self._release = None
        self.info = empty_info()
        self.available = False
        self.target_slot = ""
        self._set_state("idle")
        for path in (PENDING_PATH, STAGING_PATH):
            try:
                path.unlink()
            except OSError:
                pass
        return True

    def apply(self) -> bool:
        """Commit an explicitly prepared release into the inactive slot."""
        if self.state != "ready" or not self.target_slot:
            self.error = "nenhum release preparado"
            return False
        self.error = ""
        self._set_state("applying")
        ok, detail = self._run_script(
            "commit", str(PENDING_PATH), self.target_slot, self.info.get("version", "")
        )
        if not ok:
            self.error = detail
            self._set_state("failed")
            return False
        previous = self._slots["current"]
        self._slots = {
            "current": self.target_slot,
            "previous": previous,
            "version": self.info.get("version", ""),
        }
        self._save_slots()
        self._set_state("success")
        return True

    def rollback(self) -> bool:
        """Return to the previous slot after a commit or a failed attempt."""
        if self.state not in ("ready", "success", "failed") or not self.target_slot:
            self.error = "nada para reverter"
            return False
        ok, detail = self._run_script("rollback", self.target_slot, self._slots["current"])
        if not ok:
            self.error = detail
            self._set_state("failed")
            return False
        if self.state == "success":
            current = self._slots["previous"]
            self._slots = {
                "current": current,
                "previous": self.target_slot,
                "version": "",
            }
            self._save_slots()
        self.target_slot = ""
        self.info = empty_info()
        self._set_state("idle")
        return True
