"""Archy Cloud: encrypted backup of the device state directly to the VPS.

Transfers use SSH with a pinned host key and dedicated known_hosts file.  The
archive is encrypted locally with AES-GCM (or an authenticated HMAC stream when
``cryptography`` is unavailable) before it leaves the Pi.
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import platform
import re
import shlex
import shutil
import subprocess
import tarfile
import time

from .config import APP_DIR, DATA_DIR
from .securefs import (
    atomic_write_bytes,
    atomic_write_json,
    read_json,
    safe_extract_tar,
    safe_path,
    safe_subpath,
)
from .security import decrypt_bytes, derive_key, encrypt_bytes

CLOUD_DIR = DATA_DIR / "cloud"
SECRET_PATH = CLOUD_DIR / "secret.key"
KNOWN_HOSTS_PATH = CLOUD_DIR / "known_hosts"
RESTORE_DIR = CLOUD_DIR / "restore"
LAST_PATH = CLOUD_DIR / "last.json"
DEFAULT_HOST = "163.176.170.31"
DEFAULT_USER = "lazaro"
DEFAULT_REMOTE = "~/ArchyCloudBackup"

_MAGIC = b"ARCHYC2"
_ITERATIONS = 210_000
_MAX_ARCHIVE_BYTES = 32 * 1024 * 1024
_HOST_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,252}$")
_USER_RE = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$")
_ARCHIVE_RE = re.compile(r"^archyos-(\d{8})-(\d{6})-[0-9a-f]{4}\.tar\.gz\.enc$")
RESTORE_KEYS = {"notes.json", "vault.json", "config.json"}
RESTORE_DIRS = {"drawings", "store"}


def clean_retention(raw):
    """Normalize daily/weekly/monthly counts into safe integer bounds."""
    source = raw if isinstance(raw, dict) else {}
    result = {}
    for key, default in (("daily", 7), ("weekly", 4), ("monthly", 12)):
        try:
            result[key] = max(0, min(90, int(source.get(key, default))))
        except (TypeError, ValueError):
            result[key] = default
    return result


def retention_prune(names, policy, now=None):
    """Return archive filenames outside the daily/weekly/monthly policy."""
    now = now or time.localtime()
    today = time.strftime("%Y%m%d", now)
    current_week = time.strftime("%G-W%V", now)
    current_month = time.strftime("%Y-%m", now)
    buckets = {"daily": [], "weekly": [], "monthly": []}
    for name in sorted(names, reverse=True):
        match = _ARCHIVE_RE.fullmatch(str(name))
        if not match:
            continue
        stamp = time.strptime(match.group(1) + match.group(2), "%Y%m%d%H%M%S")
        day = time.strftime("%Y%m%d", stamp)
        week = time.strftime("%G-W%V", stamp)
        month = time.strftime("%Y-%m", stamp)
        if day == today:
            buckets["daily"].append(name)
        elif week == current_week:
            buckets["weekly"].append(name)
        elif month == current_month:
            buckets["monthly"].append(name)
        else:
            buckets["monthly"].append(name)
    keep = set()
    for key, limit in policy.items():
        keep.update(buckets.get(key, [])[:limit])
    return [name for name in names if name not in keep]


class CloudService:
    def __init__(self, config):
        self.cfg = config
        self.auto = bool(self.cfg.get("cloud_auto", False))
        self.busy = False
        self.last = {}
        self.error = ""
        self._recovery_override = ""
        CLOUD_DIR.mkdir(parents=True, exist_ok=True)
        RESTORE_DIR.mkdir(parents=True, exist_ok=True)
        raw, ok = read_json(LAST_PATH, None)
        if ok and isinstance(raw, dict):
            self.last = raw

    # ------------------------------------------------------------------
    # settings
    @property
    def host(self):
        host = str(self.cfg.get("cloud_host", DEFAULT_HOST))
        return host if _HOST_RE.fullmatch(host) else DEFAULT_HOST

    @property
    def user(self):
        user = str(self.cfg.get("cloud_user", DEFAULT_USER))
        return user if _USER_RE.fullmatch(user) else DEFAULT_USER

    @property
    def remote(self):
        # Keep the tilde literal: it must be expanded by the remote shell,
        # not by pathlib on this device (which would point at /root locally).
        raw = str(self.cfg.get("cloud_remote", DEFAULT_REMOTE) or "")
        return raw[:240] or DEFAULT_REMOTE

    def _remote_dir(self):
        raw = self.remote
        if raw == "~" or raw.startswith("~/"):
            tail = raw[2:] if raw.startswith("~/") else ""
            return "$HOME" + ("/" + shlex.quote(tail) if tail else "")
        if raw.startswith("~"):
            return shlex.quote(raw)
        return shlex.quote(raw)

    def ssh_key(self):
        candidates = []
        configured = str(self.cfg.get("cloud_ssh_key", "") or "")
        if configured:
            candidates.append(pathlib.Path(configured).expanduser())
        candidates.extend(
            [
                pathlib.Path.home() / ".ssh" / "sshkey.key",
                pathlib.Path.home() / ".ssh" / "id_ed25519",
                pathlib.Path.home() / ".ssh" / "id_rsa",
                APP_DIR / "data" / "cloud" / "id_ed25519",
            ]
        )
        return next((p for p in candidates if p.is_file()), None)

    def passphrase(self):
        key = self.ssh_key()
        if key is not None:
            try:
                return hashlib.sha256(key.read_bytes()).hexdigest()
            except OSError:
                pass
        configured = str(self.cfg.get("cloud_passphrase", "") or "")
        if configured:
            return configured
        if not SECRET_PATH.exists():
            atomic_write_bytes(SECRET_PATH, os.urandom(32).hex().encode("ascii"), 0o600)
        try:
            return SECRET_PATH.read_text(encoding="ascii").strip()
        except OSError:
            raise RuntimeError("Chave de cifragem indisponivel")

    # ------------------------------------------------------------------
    # retention policy (daily / weekly / monthly)
    def retention(self):
        raw = self.cfg.get("cloud_retention", None)
        return clean_retention(raw if isinstance(raw, dict) else {
            "daily": self.cfg.get("cloud_retain", 7),
            "weekly": 4,
            "monthly": 12,
        })

    def set_retention(self, payload):
        raw = payload if isinstance(payload, dict) else None
        if raw is None:
            try:
                raw = json.loads(str(payload or ""))
            except (ValueError, TypeError):
                raw = None
        if not isinstance(raw, dict):
            return False
        policy = clean_retention(raw)
        self.cfg.set("cloud_retention", policy)
        self.cfg.set("cloud_retain", policy["daily"])
        self.error = ""
        return True

    def _prune_command(self, remote, current_name=""):
        """Build a shell command that removes archives outside the policy."""
        ok, output, _ = self._ssh(
            f"cd {remote} && ls -1t archyos-*.tar.gz.enc 2>/dev/null", timeout=18
        )
        if not ok:
            return ""
        names = [line.strip() for line in output.splitlines()
                 if _ARCHIVE_RE.fullmatch(line.strip()) and line.strip() != current_name]
        doomed = retention_prune(names, self.retention())
        if not doomed:
            return ""
        quoted = " ".join(shlex.quote(name) for name in doomed[:200])
        return f" && cd {remote} && rm -f -- {quoted}"

    # ------------------------------------------------------------------
    # SSH hardening
    def _known_hosts(self):
        configured = str(self.cfg.get("cloud_known_hosts", "") or "").strip()
        if configured:
            try:
                current = KNOWN_HOSTS_PATH.read_text(encoding="utf-8")
            except OSError:
                current = ""
            if current.strip() != configured:
                atomic_write_bytes(
                    KNOWN_HOSTS_PATH, (configured[:16384] + "\n").encode("utf-8"), 0o600
                )
        elif not KNOWN_HOSTS_PATH.exists():
            env_entry = str(os.environ.get("ARCHY_CLOUD_KNOWN_HOSTS", "") or "").strip()
            if env_entry:
                atomic_write_bytes(
                    KNOWN_HOSTS_PATH, (env_entry[:16384] + "\n").encode("utf-8"), 0o600
                )
        try:
            entries = KNOWN_HOSTS_PATH.read_text(encoding="utf-8").strip()
        except OSError:
            entries = ""
        if not entries:
            # First trusted connection: fetch and pin the host key once.  The
            # user never has to paste cloud_known_hosts by hand on the Pi.
            ok, message = self.pin_host_key()
            if ok:
                try:
                    entries = KNOWN_HOSTS_PATH.read_text(encoding="utf-8").strip()
                except OSError:
                    entries = ""
            if not entries:
                raise RuntimeError(message or "Nao foi possivel fixar a chave do VPS")
        return str(KNOWN_HOSTS_PATH)

    def pin_host_key(self, entry=None):
        """Explicitly pin an SSH host key (interactive setup helper)."""
        try:
            if not entry:
                # Prefer ssh itself.  Some ssh-keyscan builds (notably the one
                # shipped with Windows OpenSSH) cannot negotiate the KEX
                # algorithms offered by the VPS and fail with
                # "choose_kex: unsupported KEX method".  ssh writes the same
                # verified key to a throwaway known_hosts and works everywhere.
                probe = CLOUD_DIR / "known_hosts.pin.tmp"
                try:
                    probe.unlink()
                except OSError:
                    pass
                args = [
                    "ssh", "-o", "BatchMode=yes",
                    "-o", "ConnectTimeout=10",
                    "-o", "StrictHostKeyChecking=accept-new",
                    "-o", f"UserKnownHostsFile={probe}",
                    "-o", f"GlobalKnownHostsFile={os.devnull}",
                    "-o", "NumberOfPasswordPrompts=0",
                    "-o", "LogLevel=ERROR",
                ]
                key = self.ssh_key()
                if key is not None:
                    args += ["-i", str(key)]
                result = subprocess.run(
                    args + [f"{self.user}@{self.host}", "true"],
                    capture_output=True,
                    text=True,
                    timeout=18,
                )
                if result.returncode == 0:
                    try:
                        entry = probe.read_text(encoding="utf-8").strip()
                    except OSError:
                        entry = ""
                try:
                    probe.unlink()
                except OSError:
                    pass
            if not entry:
                result = subprocess.run(
                    ["ssh-keyscan", "-t", "ed25519", self.host],
                    capture_output=True,
                    text=True,
                    timeout=15,
                )
                entry = result.stdout.strip()
                if result.returncode != 0 or not entry:
                    return False, (result.stderr or "ssh-keyscan falhou").strip()[:140]
            entry = str(entry).strip().splitlines()[0].strip()
            if len(entry) > 1024 or "ssh-" not in entry or not entry.split()[0]:
                return False, "Host key invalida"
            atomic_write_bytes(KNOWN_HOSTS_PATH, (entry + "\n").encode("utf-8"), 0o600)
            self.cfg.set("cloud_known_hosts", entry)
            self.error = ""
            return True, "Host key do VPS fixada"
        except Exception as exc:
            self.error = str(exc)[:160]
            return False, self.error

    def _ssh_options(self):
        known_hosts = self._known_hosts()
        options = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            "-o", "StrictHostKeyChecking=yes",
            "-o", f"UserKnownHostsFile={known_hosts}",
            "-o", f"GlobalKnownHostsFile={os.devnull}",
            "-o", "NumberOfPasswordPrompts=0",
            "-o", "LogLevel=ERROR",
        ]
        args = ["ssh"]
        key = self.ssh_key()
        if key is not None:
            args += ["-i", str(key)]
        return args + options + [f"{self.user}@{self.host}"]

    def _ssh(self, command, stdin=None, timeout=35):
        try:
            args = self._ssh_options() + [str(command)]
            payload = stdin.encode("utf-8") if isinstance(stdin, str) else stdin
            result = subprocess.run(
                args,
                input=payload,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                timeout=timeout,
            )
        except Exception as exc:
            self.error = str(exc)[:160]
            return False, "", self.error
        if result.returncode != 0:
            self.error = result.stderr.decode("utf-8", "replace").strip()[:160] or "SSH falhou"
            return False, result.stdout.decode("utf-8", "replace"), self.error
        self.error = ""
        return True, result.stdout.decode("utf-8", "replace"), ""

    def _ssh_binary(self, command, destination, timeout=90):
        try:
            args = self._ssh_options() + [str(command)]
            with pathlib.Path(destination).open("wb") as out:
                result = subprocess.run(
                    args,
                    stdout=out,
                    stderr=subprocess.PIPE,
                    timeout=timeout,
                )
        except Exception as exc:
            self.error = str(exc)[:160]
            return False, self.error
        if result.returncode != 0:
            self.error = result.stderr.decode("utf-8", "replace").strip()[:160] or "Download falhou"
            return False, self.error
        self.error = ""
        return True, ""

    # ------------------------------------------------------------------
    # local encryption
    def _passphrase_for_decrypt(self):
        return self._recovery_override or self.passphrase()

    def _encrypt(self, source, target):
        salt = os.urandom(16)
        key = derive_key(self.passphrase(), salt, _ITERATIONS)
        header = _MAGIC + salt + _ITERATIONS.to_bytes(4, "big")
        atomic_write_bytes(target, header + encrypt_bytes(pathlib.Path(source).read_bytes(), key), 0o600)

    def _decrypt(self, source, target):
        blob = pathlib.Path(source).read_bytes()
        if blob.startswith(b"Salted__"):
            # Backwards compatibility with backups made by the old openssl CLI.
            env = os.environ.copy()
            env["ARCHY_CLOUD_PASS"] = self._passphrase_for_decrypt()
            legacy = CLOUD_DIR / "legacy.tmp"
            result = subprocess.run(
                [
                    "openssl", "enc", "-d", "-aes-256-cbc", "-pbkdf2", "-iter", "100000",
                    "-pass", "env:ARCHY_CLOUD_PASS", "-in", str(source), "-out", str(legacy),
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                env=env,
                timeout=120,
            )
            if result.returncode != 0:
                raise RuntimeError(
                    result.stderr.decode("utf-8", "replace").strip()[:160] or "openssl falhou"
                )
            data = legacy.read_bytes()
            legacy.unlink(missing_ok=True)
            atomic_write_bytes(target, data, 0o600)
            return
        if not blob.startswith(_MAGIC) or len(blob) < 27:
            raise ValueError("backup com formato desconhecido")
        salt = blob[7:23]
        iterations = int.from_bytes(blob[23:27], "big")
        key = derive_key(self._passphrase_for_decrypt(), salt, iterations)
        atomic_write_bytes(target, decrypt_bytes(blob[27:], key), 0o600)

    # ------------------------------------------------------------------
    # archive
    def _archive(self):
        path = CLOUD_DIR / "pending.tar.gz"
        files = [
            (DATA_DIR / "notes.json", "notes.json"),
            (DATA_DIR / "vault.json", "vault.json"),
            (DATA_DIR / "store" / "installed.json", "store/installed.json"),
            (DATA_DIR / "config.json", "config.json"),
        ]
        drawings = DATA_DIR / "drawings"
        if drawings.is_dir():
            for item in sorted(drawings.rglob("*"))[:500]:
                if item.is_file() and not item.is_symlink():
                    rel = item.relative_to(drawings).as_posix()
                    if rel and not rel.startswith(("/", "\\")) and ".." not in rel.split("/"):
                        files.append((item, f"drawings/{rel}"))
        with tarfile.open(path, "w:gz") as tar:
            total = 0
            for source, arcname in files:
                if not source.is_file() or source.is_symlink():
                    continue
                total += source.stat().st_size
                if total > _MAX_ARCHIVE_BYTES:
                    raise ValueError("backup excede o limite de tamanho")
                tar.add(source, arcname=arcname, recursive=False)
        return path

    # ------------------------------------------------------------------
    # backup
    def backup(self):
        self.busy = True
        self.error = ""
        try:
            archive = self._archive()
            encrypted = CLOUD_DIR / "pending.tar.gz.enc"
            self._encrypt(archive, encrypted)
            stamp = time.strftime("%Y%m%d-%H%M%S")
            name = f"archyos-{stamp}-{os.urandom(2).hex()}.tar.gz.enc"
            remote = self._remote_dir()
            command = (
                f"mkdir -p {remote} && cat > {remote}/{shlex.quote(name)} "
                f"&& cp -f {remote}/{shlex.quote(name)} {remote}/latest.tar.gz.enc"
            )
            ok, _, error = self._ssh(command, stdin=encrypted.read_bytes(), timeout=90)
            if not ok:
                return False, f"SSH: {error[:140]}"

            manifest = {
                "device": platform_node(),
                "created": time.strftime("%Y-%m-%d %H:%M:%S"),
                "file": name,
                "bytes": encrypted.stat().st_size,
                "version": 2,
            }
            payload = json.dumps(manifest, ensure_ascii=False).encode("utf-8")
            ok, _, error = self._ssh(
                f"cat > {remote}/manifest.json", stdin=payload, timeout=35
            )
            if not ok:
                return False, f"Manifest: {error[:140]}"

            # Recovery key lives next to the archive so a fresh card can decrypt
            # the backup without copying the old device's secret first.
            ok, _, error = self._ssh(
                f"cat > {remote}/recovery.key && chmod 600 {remote}/recovery.key",
                stdin=self.passphrase().encode("utf-8"),
                timeout=35,
            )
            if not ok:
                return False, f"Chave de recuperação: {error[:140]}"

            # Best-effort retention: never fail a successful upload because
            # an old archive could not be listed or removed.
            try:
                prune = self._prune_command(remote, name)
                if prune:
                    self._ssh(prune, timeout=25)
            except Exception:
                pass

            self.last = manifest
            atomic_write_json(LAST_PATH, manifest)
            self.error = ""
            return True, f"Backup enviado · {manifest['created']}"
        except Exception as exc:
            self.error = str(exc)[:160]
            return False, self.error
        finally:
            self.busy = False

    # ------------------------------------------------------------------
    # status / restore
    def status(self):
        remote = self._remote_dir()
        command = (
            f"printf 'SIZE '; du -sb {remote} 2>/dev/null | cut -f1; "
            f"printf '\\nMANIFEST '; cat {remote}/manifest.json 2>/dev/null"
        )
        ok, output, error = self._ssh(command, timeout=18)
        result = {
            "ok": ok,
            "last": self.last.get("created", ""),
            "bytes": 0,
            "auto": self.auto,
            "error": "" if ok else error[:120],
        }
        for line in output.splitlines():
            if line.startswith("SIZE "):
                try:
                    result["bytes"] = max(0, int(line[5:].strip() or 0))
                except ValueError:
                    pass
            elif line.startswith("MANIFEST "):
                try:
                    manifest = json.loads(line[9:].strip())
                    if isinstance(manifest, dict):
                        self.last = manifest
                        result["last"] = str(manifest.get("created", ""))[:40]
                except (ValueError, TypeError):
                    pass
        return result

    def _prepare_snapshot(self):
        """Download, decrypt and extract the remote snapshot into RESTORE_DIR."""
        encrypted = CLOUD_DIR / "restore.enc"
        ok, error = self._ssh_binary(
            f"cat {self._remote_dir()}/latest.tar.gz.enc", encrypted, timeout=90
        )
        if not ok:
            raise RuntimeError(error or "Download falhou")
        plain = CLOUD_DIR / "restore.tar.gz"
        recovery_ok, recovery_text, _ = self._ssh(
            f"cat {self._remote_dir()}/recovery.key", timeout=18
        )
        recovery = recovery_text.strip() if recovery_ok else ""
        self._recovery_override = recovery if recovery and len(recovery) < 512 else ""
        try:
            self._decrypt(encrypted, plain)
        finally:
            self._recovery_override = ""
        shutil.rmtree(RESTORE_DIR, ignore_errors=True)
        RESTORE_DIR.mkdir(parents=True, exist_ok=True)
        safe_extract_tar(
            plain, RESTORE_DIR, max_bytes=_MAX_ARCHIVE_BYTES, max_members=500
        )
        return RESTORE_DIR

    def _copy_snapshot(self, keys=None, folders=None):
        keys = RESTORE_KEYS if keys is None else keys
        folders = RESTORE_DIRS if folders is None else folders
        copied = 0
        for name in keys:
            if name not in RESTORE_KEYS:
                continue
            source = safe_subpath(RESTORE_DIR, name)
            if source.is_file():
                atomic_write_bytes(safe_path(DATA_DIR, name), source.read_bytes(), 0o600)
                copied += 1
        for folder in folders:
            if folder not in RESTORE_DIRS:
                continue
            source_dir = DATA_DIR / folder
            restored = safe_subpath(RESTORE_DIR, folder)
            if not restored.is_dir():
                continue
            source_dir.mkdir(parents=True, exist_ok=True)
            for item in restored.rglob("*"):
                if not item.is_file() or item.is_symlink():
                    continue
                rel = item.relative_to(restored).as_posix()
                if not rel or ".." in rel.split("/"):
                    continue
                destination = safe_subpath(source_dir, rel)
                atomic_write_bytes(destination, item.read_bytes(), 0o600)
                copied += 1
        return copied

    def restore(self):
        self.busy = True
        self.error = ""
        try:
            self._prepare_snapshot()
            copied = self._copy_snapshot()
            return True, f"Restaurados {copied} itens · reinicie o ArchyOS"
        except Exception as exc:
            self.error = str(exc)[:160]
            return False, self.error
        finally:
            self.busy = False

    # ------------------------------------------------------------------
    # item 25: selective restore preview
    def _local_manifest(self):
        rows = []
        for name in sorted(RESTORE_KEYS):
            path = DATA_DIR / name
            if path.is_file():
                rows.append({"path": name, "bytes": path.stat().st_size,
                             "modified": time.strftime("%d/%m %H:%M", time.localtime(path.stat().st_mtime))})
        for folder in sorted(RESTORE_DIRS):
            path = DATA_DIR / folder
            if path.is_dir():
                files = [item for item in path.rglob("*") if item.is_file() and not item.is_symlink()]
                rows.append({"path": folder + "/", "bytes": sum(item.stat().st_size for item in files[:500]),
                             "modified": ""})
        return rows

    def restore_preview(self):
        """Compare the local state with the remote snapshot manifest."""
        result = {
            "ok": False,
            "local": self._local_manifest(),
            "remote": {},
            "changes": [],
            "error": "",
        }
        ok, output, error = self._ssh(
            f"cat {self._remote_dir()}/manifest.json 2>/dev/null", timeout=18
        )
        if not ok:
            result["error"] = error[:160] or "Manifesto remoto indisponível"
            self.error = result["error"]
            return result
        try:
            remote = json.loads(output.strip() or "{}")
            if not isinstance(remote, dict):
                raise ValueError("manifesto invalido")
        except (ValueError, TypeError) as exc:
            result["error"] = str(exc)[:160]
            return result
        result["ok"] = True
        result["remote"] = {
            "created": str(remote.get("created", ""))[:40],
            "file": str(remote.get("file", ""))[:120],
            "bytes": int(remote.get("bytes", 0) or 0),
            "device": str(remote.get("device", ""))[:80],
        }
        changes = []
        for key in sorted(RESTORE_KEYS):
            path = DATA_DIR / key
            if path.is_file():
                changes.append({
                    "path": key, "kind": "arquivo", "action": "substituir",
                    "detail": f"{path.stat().st_size} bytes no dispositivo",
                })
            else:
                changes.append({"path": key, "kind": "arquivo", "action": "criar", "detail": "ausente localmente"})
        for folder in sorted(RESTORE_DIRS):
            changes.append({
                "path": folder + "/", "kind": "pasta", "action": "mesclar",
                "detail": "arquivos do backup serão copiados",
            })
        result["changes"] = changes
        return result

    def apply_selective_restore(self, selection):
        """Restore only the allowlisted paths chosen in the UI."""
        self.busy = True
        self.error = ""
        try:
            raw = selection if isinstance(selection, (list, tuple, dict)) else None
            if raw is None:
                raw = json.loads(str(selection or ""))
            if isinstance(raw, dict):
                selected = raw.get("files", raw.get("selection", []))
            else:
                selected = raw
            if not isinstance(selected, (list, tuple)) or not selected:
                raise ValueError("seleção vazia")
            allowed = RESTORE_KEYS | RESTORE_DIRS
            keys = set()
            folders = set()
            for item in selected[:50]:
                name = str(item).strip().strip("/")
                if name not in allowed:
                    raise ValueError(f"caminho não permitido: {name[:40]}")
                if name in RESTORE_KEYS:
                    keys.add(name)
                else:
                    folders.add(name)
            self._prepare_snapshot()
            copied = self._copy_snapshot(keys=keys, folders=folders)
            return True, f"Restaurados {copied} itens selecionados · reinicie o ArchyOS"
        except Exception as exc:
            self.error = str(exc)[:160]
            return False, self.error
        finally:
            self.busy = False


def platform_node():
    try:
        return platform.node() or "archyos"
    except Exception:
        return "archyos"
