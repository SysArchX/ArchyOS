"""ArchyOS Store client: hosted catalog, packages and local install state.

The catalog and every .tar.gz live on the Oracle VPS.  Nothing is embedded in
the image: apps are downloaded and extracted only when the user installs them.
All identifiers, archive members and JSON files are validated before use.
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import re
import secrets
import shutil
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

from .config import APP_DIR, DATA_DIR
from .manifest import clean_manifest, clean_v2_fields, clean_version, manifest_schema
from .securefs import (
    UnsafeInput,
    atomic_write_bytes,
    atomic_write_json,
    read_json,
    require_app_id,
    require_package,
    safe_extract_tar,
    safe_path,
    valid_app_id,
    valid_package,
)

DEFAULT_STORE_URL = "http://163.176.170.31:8090"
CACHE_DIR = DATA_DIR / "store"
CATALOG_CACHE = CACHE_DIR / "catalog.json"
INSTALLED_PATH = CACHE_DIR / "installed.json"
PREFS_PATH = CACHE_DIR / "preferences.json"
PACKAGE_CACHE = CACHE_DIR / "packages"
APPS_ROOT = APP_DIR / "apps"

MAX_CATALOG_BYTES = 2 * 1024 * 1024
MAX_PACKAGE_BYTES = 64 * 1024 * 1024
MAX_CATALOG_ENTRIES = 500
SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
TINT_RE = re.compile(r"^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$")
GLYPH_RE = re.compile(r"^[A-Za-z0-9_-]{1,40}$")
VALID_MODES = {"calculator", "vault", "draw", "static", "data"}

BUILTIN_IDS = {
    "monitor",
    "files",
    "terminal",
    "wifi",
    "notes",
    "settings",
    "energy",
    "store",
}


def _clamp_int(value, low, high, default):
    try:
        return max(low, min(high, int(value)))
    except (TypeError, ValueError):
        return default


def _clean_meta(raw):
    """Normalise one catalog entry; never trust sizes, RAM, tint or scripts."""
    if not isinstance(raw, dict) or not valid_app_id(raw.get("id")):
        return None
    app_id = raw["id"]

    def text(key, limit, default=""):
        return str(raw.get(key, default) or default)[:limit]

    icon = text("icon", 40, "grid")
    if not GLYPH_RE.fullmatch(icon):
        icon = "grid"
    tint = text("tint", 7, "#0A84FF")
    if not TINT_RE.fullmatch(tint):
        tint = "#0A84FF"
    mode = text("mode", 20, "static")
    if mode not in VALID_MODES:
        mode = "static"
    digest = text("sha256", 64)
    if not SHA256_RE.fullmatch(digest):
        digest = ""

    v2 = clean_v2_fields(raw, strict=False)
    version = v2.get("version") or text("version", 32, "1.0") or "1.0"
    if manifest_schema(raw) >= 2 and not clean_version(raw.get("version"), strict=True):
        return None

    packages = []
    for item in (raw.get("pacman") or [])[:20]:
        if valid_package(item):
            packages.append(require_package(item))

    return {
        "id": app_id,
        "name": text("name", 60) or app_id,
        "category": text("category", 40, "Utilidades"),
        "description": text("description", 240),
        "icon": icon,
        "tint": tint,
        "ram": _clamp_int(raw.get("ram"), 1, 512, 12),
        "size": _clamp_int(raw.get("size"), 0, 1_000_000, 12),
        "mode": mode,
        "version": version,
        "pacman": packages,
        "command": text("command", 160),
        "sha256": digest,
        "permissions": v2.get("permissions", []),
        "dependencies": v2.get("dependencies", []),
        "changelog": v2.get("changelog", ""),
        "minOsVersion": v2.get("minOsVersion", "1.0.0"),
        **({"capabilities": v2["capabilities"]} if "capabilities" in v2 else {}),
    }


def _clean_catalog(raw):
    """Return a validated list, or ``None`` when the catalog is unusable."""
    if isinstance(raw, dict):
        # Optional embedded digest: sha256 over the canonical JSON of the list.
        entries = raw.get("apps", raw.get("catalog"))
        digest = str(raw.get("sha256", "") or "")
        if not isinstance(entries, list) or not SHA256_RE.fullmatch(digest):
            return None
        canonical = json.dumps(entries, sort_keys=True, separators=(",", ":")).encode("utf-8")
        if hashlib.sha256(canonical).hexdigest().lower() != digest.lower():
            return None
        raw = entries
    if not isinstance(raw, list) or len(raw) > MAX_CATALOG_ENTRIES:
        return None
    cleaned = []
    seen = set()
    for item in raw:
        meta = _clean_meta(item)
        if meta is None or meta["id"] in seen:
            return None
        seen.add(meta["id"])
        cleaned.append(meta)
    return cleaned


def _version(value):
    parts = [int(p) for p in re.findall(r"\d+", str(value))[:4]]
    return tuple(parts or [0])


class StoreService:
    """Small, dependency-free client for the hosted app catalog."""

    def __init__(self, config):
        self.cfg = config
        self.apps = []
        self.progress = 0
        self.message = ""
        self.online = False
        self._versions = {}
        CACHE_DIR.mkdir(parents=True, exist_ok=True)

        raw, ok = read_json(INSTALLED_PATH, None)
        migrated = False
        if ok and isinstance(raw, dict):
            for app_id, version in raw.items():
                if valid_app_id(app_id):
                    self._versions[app_id] = str(version)[:32] or "1.0"
                    migrated = migrated or not isinstance(version, str)
        elif ok and isinstance(raw, list):
            for app_id in raw:
                if valid_app_id(app_id):
                    self._versions[app_id] = "1.0"
            migrated = True
        if migrated:
            self._record()
        self._installed = set(self._versions) | set(BUILTIN_IDS)

        cached, ok = read_json(CATALOG_CACHE, None)
        if ok:
            cleaned = _clean_catalog(cached)
            if cleaned is not None:
                self.apps = cleaned
        if not self.apps:
            baked_path = APP_DIR / "store" / "catalog.json"
            baked, ok = read_json(baked_path, None)
            cleaned = _clean_catalog(baked) if ok else None
            if cleaned is not None:
                self.apps = cleaned
                atomic_write_json(CATALOG_CACHE, self.apps)

        # User state for items 17-22: favorites, recents, collections,
        # offline package cache and dependency consent.
        self.favorites = []
        self.recent = []
        self.collections = []
        self.consented = set()
        self.offline_cache = True
        self._load_prefs()

    def _load_prefs(self):
        raw, ok = read_json(PREFS_PATH, None)
        if not ok or not isinstance(raw, dict):
            return
        self.favorites = [
            str(item) for item in (raw.get("favorites") or [])[:200]
            if valid_app_id(item)
        ]
        self.recent = [
            str(item) for item in (raw.get("recent") or [])[:30]
            if valid_app_id(item)
        ]
        collections = []
        for item in (raw.get("collections") or [])[:40]:
            if not isinstance(item, dict):
                continue
            name = str(item.get("name", "")).strip()[:60]
            members = [str(member) for member in (item.get("apps") or [])[:100]
                       if valid_app_id(member)]
            if name:
                collections.append({
                    "id": str(item.get("id", name))[:80],
                    "name": name,
                    "apps": members,
                })
        self.collections = collections
        self.consented = {
            str(item) for item in (raw.get("consented") or [])[:200]
            if valid_app_id(item)
        }
        self.offline_cache = bool(raw.get("offline_cache", True))

    def _save_prefs(self):
        atomic_write_json(PREFS_PATH, {
            "favorites": self.favorites,
            "recent": self.recent,
            "collections": self.collections,
            "consented": sorted(self.consented),
            "offline_cache": self.offline_cache,
        }, 0o600)

    @property
    def base_url(self):
        raw = str(self.cfg.get("store_url", DEFAULT_STORE_URL)).rstrip("/")
        return raw if raw.startswith(("http://", "https://")) else DEFAULT_STORE_URL

    def installed_ids(self):
        return sorted(self._installed)

    def is_installed(self, app_id):
        return str(app_id) in self._installed

    def _record(self):
        atomic_write_json(
            INSTALLED_PATH,
            {key: self._versions[key] for key in sorted(self._versions)},
        )

    # ------------------------------------------------------------------
    # catalog
    def _fetch_catalog(self):
        url = self.base_url + "/catalog.json"
        with urllib.request.urlopen(url, timeout=8) as response:
            payload = response.read(MAX_CATALOG_BYTES + 1)
        if len(payload) > MAX_CATALOG_BYTES:
            raise ValueError("catalogo muito grande")
        raw = json.loads(payload.decode("utf-8"))

        # Optional sidecar digest.  A missing sidecar is not an error; a wrong
        # one is, and in that case the previously cached catalog is kept.
        try:
            with urllib.request.urlopen(url + ".sha256", timeout=5) as response:
                digest = response.read(128).decode("ascii", "replace").strip().split()[0]
            if SHA256_RE.fullmatch(digest) and hashlib.sha256(payload).hexdigest() != digest.lower():
                raise ValueError("sha256 do catalogo nao confere")
        except (urllib.error.URLError, OSError, ValueError, IndexError) as exc:
            if "sha256" in str(exc):
                raise
        except Exception:
            pass

        cleaned = _clean_catalog(raw)
        if cleaned is None:
            raise ValueError("catalogo invalido")
        return cleaned

    def refresh(self):
        """Return (catalog, online). Fall back to the last good cached catalog."""
        try:
            self.apps = self._fetch_catalog()
            atomic_write_json(CATALOG_CACHE, self.apps)
            self.online = True
            self.message = f"{len(self.apps)} apps no catalogo da VPS"
        except Exception as exc:
            self.online = False
            self.message = f"Catalogo local · {exc.__class__.__name__}"
        self.progress = 100
        return list(self.apps), self.online

    def meta(self, app_id):
        if not valid_app_id(app_id):
            return None
        return next((item for item in self.apps if item["id"] == app_id), None)

    def update_available(self):
        """True when the catalog advertises a newer version of an installed app."""
        for meta in self.apps:
            app_id = meta["id"]
            if app_id in BUILTIN_IDS or not self.is_installed(app_id):
                continue
            installed = self._versions.get(app_id)
            if not installed or _version(meta.get("version")) > _version(installed):
                return True
        return False

    def updates(self):
        """Installed apps with a newer hosted version and their changelog."""
        result = []
        for meta in self.apps:
            app_id = meta["id"]
            if app_id in BUILTIN_IDS or not self.is_installed(app_id):
                continue
            installed = self._versions.get(app_id) or "1.0"
            if _version(meta.get("version", "1.0")) > _version(installed):
                item = dict(meta)
                item["installedVersion"] = installed
                item["changelog"] = str(meta.get("changelog", ""))[:4000]
                result.append(item)
        return result

    # ------------------------------------------------------------------
    # favorites, recents, collections, offline cache and dependencies
    def favorites_list(self):
        return [dict(meta) for meta in self.apps if meta["id"] in self.favorites]

    def toggle_favorite(self, app_id):
        if not valid_app_id(app_id):
            return False
        if app_id in self.favorites:
            self.favorites.remove(app_id)
        else:
            self.favorites.insert(0, app_id)
            del self.favorites[200:]
        self._save_prefs()
        return True

    def recent_installed(self):
        result = []
        for app_id in self.recent[:30]:
            meta = self.meta(app_id)
            result.append(dict(meta) if meta else {"id": app_id, "name": app_id})
        return result

    def _note_recent(self, app_id):
        if valid_app_id(app_id):
            self.recent = [app_id] + [item for item in self.recent if item != app_id]
            del self.recent[30:]
            self._save_prefs()

    def collections(self):
        return [dict(item) for item in self.collections]

    def add_collection(self, payload):
        raw = payload if isinstance(payload, dict) else None
        if raw is None:
            try:
                raw = json.loads(str(payload or ""))
            except (ValueError, TypeError):
                raw = None
        if not isinstance(raw, dict):
            return False
        name = str(raw.get("name", "")).strip()[:60]
        if not name:
            return False
        apps = [str(item) for item in (raw.get("apps") or [])[:100] if valid_app_id(item)]
        entry = {
            "id": str(raw.get("id") or re.sub(r"[^a-z0-9]+", "-", name.lower())).strip("-")[:80] or name[:80],
            "name": name,
            "apps": apps,
        }
        for index, existing in enumerate(self.collections):
            if existing["id"] == entry["id"]:
                self.collections[index] = entry
                break
        else:
            self.collections.insert(0, entry)
            del self.collections[40:]
        self._save_prefs()
        return True

    def set_offline_cache(self, enabled):
        self.offline_cache = bool(enabled)
        self._save_prefs()
        return self.offline_cache

    def cached_package(self, app_id, version=""):
        try:
            base = safe_path(PACKAGE_CACHE, require_app_id(app_id))
        except UnsafeInput:
            return None
        candidates = [base / f"{version}.tar.gz"] if re.fullmatch(r"[0-9A-Za-z._+-]{1,32}", str(version or "")) else []
        candidates.append(base / "latest.tar.gz")
        return next((item for item in candidates if item.is_file() and not item.is_symlink()), None)

    def dependency_prompt(self, app_id):
        """Describe packages/app dependencies that require user consent."""
        meta = self.meta(app_id) if valid_app_id(app_id) else None
        if meta is None:
            return {}
        packages = [str(item) for item in (meta.get("pacman") or [])[:20] if valid_package(item)]
        dependencies = [str(item) for item in (meta.get("dependencies") or [])[:20] if valid_app_id(item)]
        permissions = [str(item) for item in (meta.get("permissions") or [])[:20]]
        # Only the packages the installer really runs through pacman, and other
        # apps, are worth stopping for.  Declared permissions are reviewed in the
        # permissions sheet and enforced at runtime, so gating the install on them
        # dead-ended every app that declares one.
        required = bool(packages or dependencies)
        return {
            "id": meta["id"],
            "name": str(meta.get("name", meta["id"])),
            "pacman": packages,
            "dependencies": dependencies,
            "permissions": permissions,
            "required": required,
            "consented": meta["id"] in self.consented,
            "message": (
                "Este app instala pacotes do sistema ou depende de outros apps."
                if required else "Sem dependências adicionais."
            ),
        }

    def confirm_dependencies(self, app_id, accepted):
        if not valid_app_id(app_id):
            return False
        if accepted:
            self.consented.add(app_id)
        else:
            self.consented.discard(app_id)
        self._save_prefs()
        return True

    # ------------------------------------------------------------------
    # app paths and install state
    def app_dir(self, app_id):
        return safe_path(APPS_ROOT, require_app_id(app_id))

    def source(self, app_id):
        try:
            candidate = safe_path(self.app_dir(app_id), "app.qml")
        except UnsafeInput:
            return ""
        return candidate.as_posix() if candidate.exists() else ""

    def install(self, app_id, progress=None):
        """Download (or reuse cache) and atomically install one hosted app."""
        try:
            app_id = require_app_id(app_id)
        except UnsafeInput as exc:
            return False, str(exc)

        def report(value, text):
            self.progress = int(value)
            self.message = str(text)
            if progress:
                try:
                    progress(int(value), str(text))
                except Exception:
                    pass

        meta = self.meta(app_id)
        if meta is None:
            return False, "App nao encontrado no catalogo"
        if app_id in BUILTIN_IDS:
            return False, "App de fabrica ja instalado"
        prompt = self.dependency_prompt(app_id)
        if prompt["required"] and app_id not in self.consented:
            return False, "Confirme as dependências antes de instalar"

        token = secrets.token_hex(4)
        report(4, f"Baixando {meta['name']}…")
        url = f"{self.base_url}/packages/{urllib.parse.quote(app_id)}.tar.gz"
        try:
            staging = safe_path(APPS_ROOT, f".store-{app_id}-{int(time.time())}-{token}")
            archive = safe_path(APPS_ROOT, f".store-{app_id}-{token}.tar.gz")
            final = self.app_dir(app_id)
            backup = safe_path(APPS_ROOT, f".backup-{app_id}-{token}") if final.exists() else None
        except UnsafeInput as exc:
            return False, str(exc)

        digest = hashlib.sha256()
        try:
            staging.mkdir(parents=True, exist_ok=True)
            cached = self.cached_package(app_id, meta.get("version", "")) if self.offline_cache else None
            if cached is not None and cached.stat().st_size <= MAX_PACKAGE_BYTES:
                raw = cached.read_bytes()
                archive.write_bytes(raw)
                digest.update(raw)
                report(30, "Pacote do cache offline")
            else:
                request = urllib.request.Request(url, headers={"User-Agent": "ArchyOS-Store/1.0"})
                done = 0
                with urllib.request.urlopen(request, timeout=45) as response, archive.open("wb") as out:
                    declared = int(response.headers.get("Content-Length") or 0)
                    if declared > MAX_PACKAGE_BYTES:
                        raise ValueError("pacote muito grande")
                    while True:
                        chunk = response.read(64 * 1024)
                        if not chunk:
                            break
                        done += len(chunk)
                        if done > MAX_PACKAGE_BYTES:
                            raise ValueError("pacote excede o limite")
                        out.write(chunk)
                        digest.update(chunk)
                        value = 8 + int(52 * done / declared) if declared else 35
                        report(min(60, value), f"Baixando {done // 1024} KB")
                if not done:
                    raise ValueError("pacote vazio")
            if meta.get("sha256") and digest.hexdigest() != meta["sha256"].lower():
                raise ValueError("sha256 do pacote nao confere")

            if self.offline_cache:
                cache_dir = safe_path(PACKAGE_CACHE, require_app_id(app_id))
                cache_dir.mkdir(parents=True, exist_ok=True)
                version = str(meta.get("version", "1.0"))
                if re.fullmatch(r"[0-9A-Za-z._+-]{1,32}", version):
                    atomic_write_bytes(cache_dir / f"{version}.tar.gz", archive.read_bytes(), 0o600)

            report(65, "Extraindo…")
            safe_extract_tar(
                archive,
                staging,
                allowed_prefix=app_id,
                max_bytes=MAX_PACKAGE_BYTES,
                max_members=500,
            )
            manifest_path = safe_path(staging, app_id, "manifest.json")
            manifest, ok = read_json(manifest_path, None)
            if not ok or not isinstance(manifest, dict):
                raise ValueError("manifest ausente no pacote")
            validated = clean_manifest(manifest, app_id=app_id)
            if validated is None:
                raise ValueError("manifesto do pacote invalido")

            packages = [require_package(item) for item in (meta.get("pacman") or [])[:20]]
            if packages and os.name != "nt":
                report(78, "Instalando pacotes do Arch…")
                argv = ["pacman", "-S", "--noconfirm", "--noprogressbar"] + packages
                try:
                    result = subprocess.run(
                        argv, timeout=240, stdout=subprocess.PIPE,
                        stderr=subprocess.STDOUT, text=True, errors="replace", check=False,
                    )
                except FileNotFoundError as exc:
                    raise RuntimeError("pacman indisponivel") from exc
                if result.returncode != 0:
                    detail = (result.stdout or "").strip()[-180:]
                    raise RuntimeError(f"pacman falhou ({result.returncode}) · {detail}")

            # Transactional swap: keep the previous version until the new tree
            # is fully validated, and roll it back on any later failure.
            if backup is not None:
                final.replace(backup)
            try:
                safe_path(staging, app_id).replace(final)
            except Exception:
                if backup is not None and backup.exists() and not final.exists():
                    backup.replace(final)
                raise
            if backup is not None:
                shutil.rmtree(backup, ignore_errors=True)
            self._versions[app_id] = str(meta.get("version") or "1.0")
            self._installed.add(app_id)
            self._record()
            self._note_recent(app_id)
            report(100, f"{meta['name']} instalado")
            return True, self.message
        except Exception as exc:
            report(0, f"Falha: {exc}")
            return False, self.message
        finally:
            if backup is not None and backup.exists() and not final.exists():
                try:
                    backup.replace(final)
                except OSError:
                    pass
            shutil.rmtree(staging, ignore_errors=True)
            try:
                archive.unlink(missing_ok=True)
            except OSError:
                pass

    def uninstall(self, app_id):
        try:
            app_id = require_app_id(app_id)
        except UnsafeInput as exc:
            return False, str(exc)
        if app_id in BUILTIN_IDS:
            return False, "Apps de fabrica nao podem ser removidos"
        target = self.app_dir(app_id)
        try:
            shutil.rmtree(target, ignore_errors=True)
            self._installed.discard(app_id)
            self._versions.pop(app_id, None)
            self._record()
            return True, f"{app_id} desinstalado"
        except Exception as exc:
            return False, str(exc)
