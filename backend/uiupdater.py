"""Lightweight, explicit UI/config update channel for ArchyOS.

This channel is separate from the full-image A/B updater in ``backend/updater``.
It downloads a small tar archive, verifies it, stages it into the inactive UI
slot and only swaps the ``current``/``previous`` pointers when the user calls
``apply()`` explicitly.  Nothing here runs on its own.
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import tarfile
import tempfile
import urllib.parse
import urllib.request

from . import flags as feature_flags
from .config import APP_DIR, DATA_DIR
from .manifest import clean_version
from .securefs import (
    UnsafeInput,
    atomic_write_json,
    atomic_write_text,
    read_json,
    safe_extract_tar,
    safe_subpath,
)

DEFAULT_MANIFEST_URL = "http://163.176.170.31:8090/updates/ui/ui-update.json"
UI_UPDATE_SCRIPT = pathlib.Path("/usr/local/bin/archyos-ui-update")
IMAGE_ROOT = pathlib.Path("/var/lib/archyos/ui-update")
RELEASE_CONFIG_PATH = APP_DIR / "packaging" / "release-config.json"
STATE_PATH = DATA_DIR / "ui-update" / "state.json"
SLOT_DIR = DATA_DIR / "ui-update" / "slots"

STATES = frozenset({"idle", "available", "ready", "applying", "success", "failed"})
SLOTS = ("a", "b")
MAX_PAYLOAD_BYTES = 128 * 1024 * 1024
MAX_MANIFEST_BYTES = 64 * 1024
MAX_MEMBERS = 1000
SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
RELEASED_RE = re.compile(r"^\d{4}-\d{2}-\d{2}(?:[T ][0-9:+-]{1,20}Z?)?$")
CREDENTIAL_KEYS = frozenset(
    {
        "auth", "authorization", "credential", "key", "apikey", "api_key",
        "password", "passwd", "secret", "sig", "signature", "token",
        "user", "username",
    }
)

# Only these paths may ever be written by a UI update package.  The store
# entries match the allowlist enforced by packaging/archyos-ui-update; broader
# trees such as data/, notes/, vault/ and trash/ are always refused.
ALLOWED_FILES = frozenset(
    {
        "Main.qml",
        "README.md",
        "packaging/release-config.json",
        "store/apps_data.py",
        "store/build_packages.py",
        "store/server.py",
    }
)
ALLOWED_TREES = frozenset({"apps", "backend", "icons", "ui"})
ALLOWED_DIRS = ALLOWED_TREES | {"packaging", "store"}


def empty_info() -> dict:
    return {
        "version": "",
        "released": "",
        "sha256": "",
        "size": 0,
        "changelog": "",
        "baseVersion": "",
    }


def validate_url(value: object) -> str:
    """Accept only plain http(s) URLs without userinfo or credential params."""
    url = str(value or "").strip()
    parsed = urllib.parse.urlparse(url)
    if (
        not url
        or len(url) > 512
        or any(ord(char) < 32 for char in url)
        or parsed.scheme not in ("http", "https")
        or not parsed.netloc
        or "@" in parsed.netloc
        or parsed.username
        or parsed.password
        or parsed.fragment
    ):
        raise ValueError("url de atualizacao de UI invalida")
    for key, _ in urllib.parse.parse_qsl(parsed.query, keep_blank_values=True):
        if key.strip().lower() in CREDENTIAL_KEYS:
            raise ValueError("url de atualizacao nao pode conter credenciais")
    return url


def bundle_url_from_manifest_url(manifest_url: object, version: object) -> str:
    """Derive ``ui-update-<version>.tar.gz`` from the configured manifest URL.

    The QML contract exposes uiUpdateInfo without the download URL, so the
    one-button flow needs a deterministic fallback that matches the URLs
    produced by scripts/build-ui-update.sh.
    """
    url = validate_url(manifest_url)
    clean = clean_version(version, strict=True)
    if not clean:
        raise ValueError("versao do manifesto UI invalida")
    parsed = urllib.parse.urlparse(url)
    path = parsed.path
    name = f"ui-update-{clean}.tar.gz"
    if path.endswith("ui-update.json"):
        new_path = path[: -len("ui-update.json")] + name
    elif path.endswith("/"):
        new_path = path + name
    elif "/" in path:
        new_path = path.rsplit("/", 1)[0] + "/" + name
    else:
        new_path = "/" + name
    return validate_url(
        urllib.parse.urlunparse(parsed._replace(path=new_path, params="", query="", fragment=""))
    )


def validate_manifest(raw: object) -> dict:
    """Validate a UI manifest before downloading or writing anything."""
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except (TypeError, ValueError) as exc:
            raise ValueError("manifesto UI JSON invalido") from exc
    if not isinstance(raw, dict):
        raise ValueError("manifesto UI invalido")

    version = clean_version(raw.get("version"), strict=True)
    if not version:
        raise ValueError("versao do manifesto UI invalida")

    digest = str(raw.get("sha256") or "").strip().lower()
    if not SHA256_RE.fullmatch(digest):
        raise ValueError("sha256 do manifesto UI invalido")

    url = validate_url(raw.get("url"))

    try:
        size = int(raw.get("size"))
    except (TypeError, ValueError) as exc:
        raise ValueError("tamanho do manifesto UI invalido") from exc
    if size < 1 or size > MAX_PAYLOAD_BYTES:
        raise ValueError("tamanho do manifesto UI fora do limite")

    released = str(raw.get("released") or "").strip()[:40]
    if not released or not RELEASED_RE.fullmatch(released):
        raise ValueError("data do manifesto UI invalida")

    changelog = raw.get("changelog")
    if not isinstance(changelog, str) or len(changelog) > 4000:
        raise ValueError("changelog do manifesto UI invalido")

    base_version = ""
    for key in ("baseVersion", "minOsVersion"):
        value = raw.get(key)
        if value in (None, ""):
            continue
        cleaned = clean_version(value, strict=True)
        if not cleaned:
            raise ValueError(f"{key} do manifesto UI invalido")
        base_version = cleaned
        break

    return {
        "version": version,
        "released": released,
        "sha256": digest,
        "size": size,
        "url": url,
        "changelog": changelog,
        "baseVersion": base_version,
    }


def info_from_manifest(manifest: dict) -> dict:
    return {key: manifest.get(key, empty_info()[key]) for key in empty_info()}


def _version_key(version: object):
    """Semver ordering key; build metadata is ignored."""
    text = clean_version(version, strict=True)
    if not text:
        return None
    base = text.split("+", 1)[0]
    core, separator, prerelease = base.partition("-")
    try:
        numbers = tuple(int(part) for part in core.split("."))
    except ValueError:
        return None
    if len(numbers) != 3:
        return None
    if not separator:
        return numbers, (1,)
    identifiers = []
    for item in prerelease.split("."):
        if item.isdigit():
            identifiers.append((0, int(item), 0))
        else:
            identifiers.append((1, 0, item))
    return numbers, (0, tuple(identifiers))


def version_newer(candidate: object, current: object) -> bool:
    """True when *candidate* is a strictly newer semver than *current*."""
    left = _version_key(candidate)
    right = _version_key(current)
    if left is None:
        return False
    if right is None:
        return True
    return left > right


def allowed_path(relative: str, is_dir: bool = False) -> bool:
    """Check one tar/stage path against the rigid UI update allowlist."""
    text = str(relative).strip()
    if not text or "\\" in text or "\x00" in text or text.startswith(("/", "\\")):
        return False
    parts = pathlib.PurePosixPath(text).parts
    if not parts or any(part in (".", "..") for part in parts):
        return False
    if is_dir:
        return parts[0] in ALLOWED_DIRS
    if parts[0] in ALLOWED_TREES and len(parts) > 1:
        return True
    return text in ALLOWED_FILES


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Refuse redirects that leave http(s) or introduce URL credentials."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        validate_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class UiUpdateManager:
    """Explicit small UI update state machine with two local slots."""

    def __init__(self, config=None, root=None):
        self.cfg = config
        explicit_root = root is not None
        self.root = pathlib.Path(root).resolve() if explicit_root else (DATA_DIR / "ui-update")
        self.state_path = self.root / "state.json"
        self.payload_path = self.root / "payload.tar.gz"
        # The image keeps slots under /var/lib/archyos/ui-update and exposes
        # current/previous at its root; the simulator uses data/ui-update.
        use_image_root = (
            not explicit_root
            and os.name != "nt"
            and (UI_UPDATE_SCRIPT.is_file() or IMAGE_ROOT.exists())
        )
        self.slots_dir = (IMAGE_ROOT / "slots") if use_image_root else (self.root / "slots")
        self.links_dir = IMAGE_ROOT if use_image_root else self.slots_dir
        self.state = "idle"
        self.info = empty_info()
        self.error = ""
        self.available = False
        self.target_slot = ""
        self._manifest = None
        self._slots = {"current": "a", "previous": "b"}
        baseline = self._release_version()
        self.slot_versions = {"a": baseline, "b": ""}
        self.applied_version = baseline
        self._applied = False
        self._load_state()

    # ------------------------------------------------------------------
    # packaged release settings
    @staticmethod
    def _release_config() -> dict:
        raw, ok = read_json(RELEASE_CONFIG_PATH, None)
        return raw if ok and isinstance(raw, dict) else {}

    def _release_version(self) -> str:
        release = self._release_config()
        value = release.get("uiUpdateVersion", release.get("uiVersion", release.get("version", "")))
        return clean_version(value, strict=True)

    def _helper_available(self) -> bool:
        return os.name != "nt" and UI_UPDATE_SCRIPT.is_file()

    def _manifest_url(self) -> str:
        sources = []
        if self.cfg is not None:
            sources.append(self.cfg)
        sources.append(self._release_config())
        for source in sources:
            for key in ("uiUpdateManifestUrl", "uiUpdateUrl"):
                value = source.get(key)
                if value:
                    return validate_url(value)
        return DEFAULT_MANIFEST_URL

    def _slot_dir(self, slot: str) -> pathlib.Path:
        return self.slots_dir / slot

    def _link_path(self, name: str) -> pathlib.Path:
        return self.links_dir / name

    # ------------------------------------------------------------------
    # persistence and links
    def _load_state(self) -> None:
        raw, ok = read_json(self.state_path, None)
        if not ok or not isinstance(raw, dict):
            return
        state = str(raw.get("state") or "")
        if state in STATES:
            self.state = "failed" if state == "applying" else state
        info = raw.get("info")
        if isinstance(info, dict):
            for key, value in empty_info().items():
                incoming = info.get(key, value)
                if key == "size":
                    try:
                        incoming = int(incoming)
                    except (TypeError, ValueError):
                        incoming = 0
                if isinstance(incoming, str) or key == "size":
                    if isinstance(incoming, str):
                        limit = 4000 if key == "changelog" else 200
                        self.info[key] = incoming[:limit]
                    else:
                        self.info[key] = incoming
        slots = raw.get("slots")
        if isinstance(slots, dict):
            current = str(slots.get("current") or "").lower()
            previous = str(slots.get("previous") or "").lower()
            if current in SLOTS and previous in SLOTS and current != previous:
                self._slots = {"current": current, "previous": previous}
        versions = raw.get("slotVersions")
        if isinstance(versions, dict):
            for slot in SLOTS:
                self.slot_versions[slot] = str(versions.get(slot) or "")[:32]
        stored_version = str(raw.get("appliedVersion") or "")[:32]
        self.applied_version = stored_version or self.slot_versions.get(self._slots["current"], "")
        self._applied = bool(raw.get("applied", False))
        self.available = bool(raw.get("available", False))
        target = str(raw.get("targetSlot") or "").lower()
        self.target_slot = target if target in SLOTS else ""
        self.error = str(raw.get("error") or "")[:200]

    def _persist(self) -> None:
        atomic_write_json(
            self.state_path,
            {
                "state": self.state,
                "info": dict(self.info),
                "available": bool(self.available),
                "slots": dict(self._slots),
                "slotVersions": dict(self.slot_versions),
                "applied": bool(self._applied),
                "appliedVersion": self.applied_version,
                "targetSlot": self.target_slot,
                "error": self.error,
            },
        )

    def _set_state(self, state: str) -> None:
        self.state = state if state in STATES else "failed"
        self._persist()

    def _fail(self, message: object, state: str | None = "failed") -> bool:
        self.error = str(message)[:200]
        if state is not None:
            self.state = state if state in STATES else "failed"
            try:
                self._persist()
            except OSError:
                pass
        return False

    def _enabled(self) -> bool:
        if self.cfg is not None and not feature_flags.enabled(
            "enableUiUpdates", feature_flags.load(self.cfg)
        ):
            return False
        release = self._release_config()
        value = release.get("enableUiUpdates", release.get("uiUpdates", True))
        if isinstance(value, str):
            return value.strip().lower() in ("1", "true", "yes", "on")
        return bool(value)

    def _ensure_layout(self) -> None:
        self.root.mkdir(parents=True, exist_ok=True)
        self.slots_dir.mkdir(parents=True, exist_ok=True)
        self.links_dir.mkdir(parents=True, exist_ok=True)
        for slot in SLOTS:
            self._slot_dir(slot).mkdir(exist_ok=True)
        current = self._read_link("current")
        previous = self._read_link("previous")
        if (
            current not in SLOTS
            or previous not in SLOTS
            or current == previous
        ):
            self._write_link("previous", self._slots["previous"])
            self._write_link("current", self._slots["current"])

    def _read_link(self, name: str) -> str:
        link = self._link_path(name)
        try:
            if link.is_symlink():
                target = pathlib.Path(os.readlink(link)).name.lower()
                return target if target in SLOTS else ""
            if link.is_file():
                target = link.read_text(encoding="utf-8", errors="replace").strip().lower()
                return target if target in SLOTS else ""
        except OSError:
            return ""
        return ""

    def _write_link(self, name: str, slot: str) -> None:
        if slot not in SLOTS:
            raise ValueError("slot de UI invalido")
        link = self._link_path(name)
        temporary = link.with_name(f".{name}.{os.getpid()}.tmp")
        try:
            if temporary.is_symlink() or temporary.exists():
                temporary.unlink()
        except OSError:
            pass
        if os.name != "nt":
            target = slot if self.links_dir == self.slots_dir else str(self._slot_dir(slot))
            try:
                if link.is_dir() and not link.is_symlink():
                    marker = link / ".slot"
                    if not marker.is_file():
                        raise ValueError("destino do link de UI ocupado")
                    marker.unlink()
                    link.rmdir()
                os.symlink(target, temporary)
                os.replace(temporary, link)
                return
            except (OSError, NotImplementedError, ValueError):
                try:
                    if temporary.is_symlink() or temporary.exists():
                        temporary.unlink()
                except OSError:
                    pass
        atomic_write_text(link, slot + "\n")

    def _swap_links(self, new_current: str, new_previous: str) -> None:
        old_current, old_previous = self._slots["current"], self._slots["previous"]
        try:
            self._write_link("previous", new_previous)
            self._write_link("current", new_current)
        except Exception:
            try:
                self._write_link("previous", old_previous)
                self._write_link("current", old_current)
            except Exception:
                pass
            raise

    def slots(self) -> dict:
        return {"current": self._slots["current"], "previous": self._slots["previous"]}

    # ------------------------------------------------------------------
    # network helpers
    def _open_url(self, url: str, timeout: int, user_agent: str):
        validate_url(url)
        request = urllib.request.Request(url, headers={"User-Agent": user_agent})
        opener = urllib.request.build_opener(_SafeRedirectHandler())
        response = opener.open(request, timeout=timeout)
        validate_url(response.geturl())
        return response

    def _read_url(self, url: str, limit: int, timeout: int, user_agent: str) -> bytes:
        with self._open_url(url, timeout, user_agent) as response:
            try:
                declared = int(response.headers.get("Content-Length") or 0)
            except (TypeError, ValueError):
                declared = 0
            if declared > limit:
                raise ValueError("conteudo remoto excede o limite")
            chunks = []
            total = 0
            while True:
                block = response.read(64 * 1024)
                if not block:
                    break
                total += len(block)
                if total > limit:
                    raise ValueError("conteudo remoto excede o limite")
                chunks.append(block)
        if not chunks:
            raise ValueError("conteudo remoto vazio")
        return b"".join(chunks)

    def _download(self, url: str, digest: str, size: int) -> None:
        descriptor, temporary = tempfile.mkstemp(prefix=".ui-payload.", dir=str(self.root))
        os.close(descriptor)
        hasher = hashlib.sha256()
        total = 0
        try:
            with self._open_url(url, 45, "ArchyOS-UI-Updater/1") as response:
                try:
                    declared = int(response.headers.get("Content-Length") or 0)
                except (TypeError, ValueError):
                    declared = 0
                if declared > MAX_PAYLOAD_BYTES or declared > size:
                    raise ValueError("pacote de UI maior que o declarado")
                with open(temporary, "wb") as output:
                    while True:
                        block = response.read(128 * 1024)
                        if not block:
                            break
                        total += len(block)
                        if total > size or total > MAX_PAYLOAD_BYTES:
                            raise ValueError("pacote de UI excede o limite")
                        hasher.update(block)
                        output.write(block)
                    output.flush()
                    os.fsync(output.fileno())
            if total == 0 or total != size:
                raise ValueError("tamanho do pacote de UI nao confere")
            if hasher.hexdigest().lower() != digest:
                raise ValueError("sha256 do pacote de UI nao confere")
            os.replace(temporary, self.payload_path)
        except BaseException:
            try:
                os.unlink(temporary)
            except OSError:
                pass
            raise

    # ------------------------------------------------------------------
    # archive staging
    def _check_archive_names(self, archive: pathlib.Path) -> None:
        files = 0
        with tarfile.open(archive, "r:*") as tar:
            members = tar.getmembers()
            if not members or len(members) > MAX_MEMBERS:
                raise UnsafeInput("arquivo de UI com numero de entradas invalido")
            for member in members:
                name = str(member.name or "")
                if (
                    not name
                    or name.startswith(("/", "\\"))
                    or "\x00" in name
                    or "\\" in name
                    or any(part in (".", "..") for part in pathlib.PurePosixPath(name).parts)
                ):
                    raise UnsafeInput(f"entrada insegura no arquivo de UI: {name!r}")
                if not (member.isfile() or member.isdir()):
                    raise UnsafeInput(f"entrada nao regular no arquivo de UI: {name!r}")
                if not allowed_path(name, is_dir=member.isdir()):
                    raise UnsafeInput(f"entrada fora da allowlist de UI: {name!r}")
                if member.isfile():
                    files += 1
        if not files:
            raise UnsafeInput("arquivo de UI sem arquivos permitidos")

    def _check_stage(self, stage: pathlib.Path) -> None:
        files = 0
        for item in stage.rglob("*"):
            relative = item.relative_to(stage).as_posix()
            if item.is_symlink() or not (item.is_file() or item.is_dir()):
                raise UnsafeInput(f"item inseguro no staging de UI: {relative!r}")
            if not allowed_path(relative, is_dir=item.is_dir()):
                raise UnsafeInput(f"item fora da allowlist de UI: {relative!r}")
            safe_subpath(stage, relative)
            if item.is_file():
                files += 1
        if not files:
            raise UnsafeInput("staging de UI sem arquivos permitidos")

    @staticmethod
    def _replace_slot(slot: pathlib.Path, stage: pathlib.Path) -> None:
        backup = slot.with_name(f".{slot.name}.old-{os.getpid()}")
        if backup.exists():
            shutil.rmtree(backup, ignore_errors=True)
        if slot.exists():
            os.replace(slot, backup)
        try:
            os.replace(stage, slot)
        except BaseException:
            if backup.exists():
                os.replace(backup, slot)
            raise
        if backup.exists():
            shutil.rmtree(backup, ignore_errors=True)

    def _stage_into_slot(self, target: str) -> None:
        self._check_archive_names(self.payload_path)
        destination = self._slot_dir(target)
        if self._helper_available():
            ok, detail = self._run_script("prepare", str(self.payload_path), str(destination))
            if not ok:
                raise ValueError(detail or "helper de UI falhou no prepare")
            self._check_stage(destination)
            return
        stage = pathlib.Path(tempfile.mkdtemp(prefix=f".{target}.stage-", dir=str(self.slots_dir)))
        try:
            safe_extract_tar(
                self.payload_path,
                stage,
                max_bytes=MAX_PAYLOAD_BYTES,
                max_members=MAX_MEMBERS,
            )
            self._check_stage(stage)
            self._replace_slot(destination, stage)
        except BaseException:
            shutil.rmtree(stage, ignore_errors=True)
            raise

    # ------------------------------------------------------------------
    # helper script (argv only, never a shell)
    def _run_script(self, action: str, *args: object) -> tuple[bool, str]:
        if os.name == "nt" or not UI_UPDATE_SCRIPT.is_file():
            return True, "simulado"
        argv = [str(UI_UPDATE_SCRIPT), action] + [str(item) for item in args]
        try:
            result = subprocess.run(
                argv,
                shell=False,
                timeout=300,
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

    # ------------------------------------------------------------------
    # public operations
    def check(self) -> bool:
        """Fetch the UI manifest and report whether a newer version exists."""
        self.error = ""
        if not self._enabled():
            self.error = "Canal de atualizacao de UI desativado"
            return False
        try:
            url = self._manifest_url()
            raw = self._read_url(url, MAX_MANIFEST_BYTES, 20, "ArchyOS-UI-Updater/1")
            manifest = validate_manifest(json.loads(raw))
        except Exception as exc:
            self.available = False
            if self.state in ("idle", "success", "failed"):
                return self._fail(exc, "failed")
            self.error = str(exc)[:200]
            return False
        self.info = info_from_manifest(manifest)
        self._manifest = manifest
        newer = version_newer(manifest["version"], self.applied_version)
        self.available = newer
        try:
            self._ensure_layout()
            if self.state not in ("ready", "applying"):
                self._set_state("available" if newer else ("success" if self.applied_version else "idle"))
            else:
                self._persist()
        except Exception as exc:
            return self._fail(exc, "failed")
        return newer

    def prepare_available(self) -> bool:
        """Stage the manifest already discovered by check(); never applies it."""
        if not self.available or not self._manifest:
            return self._fail("nenhum manifesto UI disponível", None)
        return self.prepare(self._manifest)

    def prepare(self, manifest_json: object) -> bool:
        """Validate, download, verify and stage an update without applying it."""
        self.error = ""
        if not self._enabled():
            return self._fail("Canal de atualizacao de UI desativado", None)
        try:
            candidate = manifest_json
            if isinstance(candidate, str):
                try:
                    candidate = json.loads(candidate)
                except (TypeError, ValueError) as exc:
                    raise ValueError("manifesto UI JSON invalido") from exc
            if isinstance(candidate, dict) and not candidate.get("url"):
                candidate = dict(candidate)
                candidate["url"] = bundle_url_from_manifest_url(
                    self._manifest_url(), candidate.get("version")
                )
            manifest = validate_manifest(candidate)
        except (TypeError, ValueError) as exc:
            return self._fail(exc, "failed")

        self.info = info_from_manifest(manifest)
        self.available = True
        try:
            self._set_state("available")
            self._ensure_layout()
            self._download(manifest["url"], manifest["sha256"], manifest["size"])
            target = "b" if self._slots["current"] == "a" else "a"
            self._stage_into_slot(target)
            self.target_slot = target
            self._set_state("ready")
        except Exception as exc:
            return self._fail(exc, "failed")
        return True

    def discard(self) -> bool:
        """Forget a staged update and remove its payload/target slot."""
        target = self.target_slot
        self.error = ""
        self.info = empty_info()
        self.available = False
        self.target_slot = ""
        self._manifest = None
        self._set_state("idle")
        try:
            self.payload_path.unlink()
        except OSError:
            pass
        if target and target != self._slots.get("current"):
            shutil.rmtree(self._slot_dir(target), ignore_errors=True)
        return True

    def apply(self) -> bool:
        """Commit an explicitly prepared update; never called automatically."""
        self.error = ""
        if not self._enabled():
            return self._fail("Canal de atualizacao de UI desativado", None)
        if self.state != "ready" or not self.target_slot:
            self.error = "nenhum pacote de UI preparado"
            return False
        try:
            self._ensure_layout()
            self._set_state("applying")
            current = self._slots["current"]
            version = str(self.info.get("version") or "")
            if self._helper_available():
                ok, detail = self._run_script(
                    "commit",
                    str(self._slot_dir(self.target_slot)),
                    str(self._link_path("current")),
                    str(self._link_path("previous")),
                )
                if not ok:
                    return self._fail(detail, "failed")
            else:
                self._swap_links(self.target_slot, current)
            self._slots = {"current": self.target_slot, "previous": current}
            self.slot_versions[self.target_slot] = version
            self.applied_version = version
            self._applied = True
            self.available = False
            self._set_state("success")
        except Exception as exc:
            return self._fail(exc, "failed")
        return True

    def rollback(self) -> bool:
        """Return to the previous slot, or discard a prepared-only package."""
        self.error = ""
        if not self._enabled():
            return self._fail("Canal de atualizacao de UI desativado", None)
        if self.state == "failed" and not self.target_slot:
            # A rejected manifest/download left the pointers untouched; just
            # clear the bookmark so the UI can leave the failed screen.
            self.info = empty_info()
            self.available = False
            self.error = ""
            self._set_state("idle")
            return True
        if not self.target_slot or self.state not in ("ready", "success", "failed"):
            self.error = "nada para reverter"
            return False
        try:
            self._ensure_layout()
            target = self.target_slot
            if self._applied or self.state == "success":
                previous = self._slots["previous"]
                if self._slots["current"] == target:
                    if self._helper_available():
                        ok, detail = self._run_script(
                            "rollback",
                            str(self._link_path("current")),
                            str(self._link_path("previous")),
                        )
                        if not ok:
                            return self._fail(detail, "failed")
                        observed = self._read_link("current")
                        restored = observed if observed in SLOTS and observed != target else previous
                    else:
                        restored = previous
                        self._swap_links(previous, target)
                    self._slots = {"current": restored, "previous": target}
                    self.applied_version = self.slot_versions.get(restored, "")
            self._applied = False
            self.target_slot = ""
            self.info = empty_info()
            self.available = False
            self._set_state("idle")
        except Exception as exc:
            return self._fail(exc, "failed")
        return True
