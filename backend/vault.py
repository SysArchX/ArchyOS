"""Local password vault encrypted at rest, strong generator and TOTP codes.

The vault key is derived from the device credential with PBKDF2-HMAC-SHA256;
entries are sealed with AES-GCM (or an authenticated HMAC stream fallback).
"""

from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import json
import os
import secrets
import struct
import string
import time

from .config import DATA_DIR
from .securefs import atomic_write_json, read_json
from .security import ITERATIONS, decrypt_bytes, derive_key, encrypt_bytes

PATH = DATA_DIR / "vault.json"
MAX_ENTRIES = 200


def _clean_entry(item):
    if not isinstance(item, dict):
        return None
    entry_id = str(item.get("id", ""))
    if not entry_id or len(entry_id) > 40:
        return None
    return {
        "id": entry_id,
        "title": str(item.get("title", "Sem título"))[:120],
        "login": str(item.get("login", ""))[:240],
        "secret": str(item.get("secret", ""))[:1024],
        "otp": str(item.get("otp", ""))[:160],
    }


class Vault:
    def __init__(self):
        self.entries = []
        self._key = None
        self._salt = os.urandom(16)
        self._iterations = ITERATIONS
        self._sealed = None
        self.locked = True
        raw, ok = read_json(PATH, None)
        if ok and isinstance(raw, dict) and int(raw.get("version", 0) or 0) == 2:
            self._sealed = raw
        elif ok and isinstance(raw, list):
            # Legacy plaintext file: migrate on the next successful unlock.
            self.entries = [
                entry for entry in (_clean_entry(item) for item in raw[:MAX_ENTRIES])
                if entry
            ]
            self._sealed = None

    @property
    def is_unlocked(self):
        return self._key is not None

    @property
    def needs_migration(self):
        return self._sealed is None and PATH.exists() and self._key is None

    @property
    def has_sealed_data(self):
        """True when an encrypted vault exists and needs its original credential."""
        return self._sealed is not None

    def unlock(self, secret):
        """Derive the vault key from the credential and decrypt the entries."""
        try:
            if not str(secret or ""):
                return False
            if self._sealed is not None:
                salt = bytes.fromhex(str(self._sealed.get("salt", "")))
                iterations = int(self._sealed.get("iterations", ITERATIONS))
                key = derive_key(secret, salt, iterations)
                blob = base64.b64decode(str(self._sealed.get("blob", "")))
                raw = json.loads(decrypt_bytes(blob, key).decode("utf-8"))
                if not isinstance(raw, list):
                    raise ValueError("cofre invalido")
                self.entries = [
                    entry for entry in (_clean_entry(item) for item in raw[:MAX_ENTRIES])
                    if entry
                ]
                self._salt, self._iterations = salt, iterations
            else:
                self._salt, self._iterations = os.urandom(16), ITERATIONS
                key = derive_key(secret, self._salt, self._iterations)
            self._key = key
            self._sealed = None
            self.locked = False
            self._save()
            return True
        except (ValueError, TypeError, binascii.Error, OSError):
            return False

    def rekey(self, secret):
        """Re-encrypt an unlocked vault with a new credential."""
        if self._key is None:
            return False
        self._salt, self._iterations = os.urandom(16), ITERATIONS
        self._key = derive_key(secret, self._salt, self._iterations)
        return self._save()

    def lock(self):
        if self._key is not None:
            self._save()
        self._key = None
        self.entries = []
        self.locked = True
        raw, ok = read_json(PATH, None)
        self._sealed = raw if ok and isinstance(raw, dict) else None

    def _save(self):
        if self._key is None:
            return False
        payload = json.dumps(self.entries, ensure_ascii=False).encode("utf-8")
        blob = base64.b64encode(encrypt_bytes(payload, self._key)).decode("ascii")
        envelope = {
            "version": 2,
            "iterations": self._iterations,
            "salt": self._salt.hex(),
            "blob": blob,
        }
        atomic_write_json(PATH, envelope, mode=0o600)
        return True

    def all(self):
        return [
            {
                "id": str(item.get("id", "")),
                "title": str(item.get("title", "")),
                "login": str(item.get("login", "")),
                "has_secret": bool(item.get("secret")),
                "has_otp": bool(item.get("otp")),
            }
            for item in self.entries
        ]

    def add(self, title, login, secret, otp=""):
        if self._key is None:
            return ""
        entry = {
            "id": secrets.token_hex(8),
            "title": str(title or "Sem título").strip()[:120],
            "login": str(login or "").strip()[:240],
            "secret": str(secret or "").strip()[:1024],
            "otp": str(otp or "").replace(" ", "").strip()[:160],
        }
        self.entries.insert(0, entry)
        del self.entries[MAX_ENTRIES:]
        self._save()
        return entry["id"]

    def remove(self, entry_id):
        if self._key is None:
            return False
        before = len(self.entries)
        self.entries = [
            entry for entry in self.entries if entry["id"] != str(entry_id)
        ]
        if len(self.entries) == before:
            return False
        self._save()
        return True

    def get(self, entry_id):
        if self._key is None:
            return None
        return next(
            (entry for entry in self.entries if entry["id"] == str(entry_id)), None
        )

    def update(self, entry_id, **fields):
        """Update a sealed entry in place; returns False while locked."""
        entry = self.get(entry_id)
        if entry is None:
            return False
        for key in ("title", "login", "secret", "otp"):
            if key in fields and fields[key] is not None:
                entry[key] = str(fields[key])[:1024]
        return self._save()

    @staticmethod
    def generate(length=20, upper=True, digits=True, symbols=True):
        alphabet = string.ascii_lowercase
        if upper:
            alphabet += string.ascii_uppercase
        if digits:
            alphabet += string.digits
        if symbols:
            alphabet += "!@#$%&*+-_?"
        length = max(6, min(64, int(length)))
        picked = [secrets.choice(alphabet) for _ in range(length)]
        if upper and not any(c in string.ascii_uppercase for c in picked):
            picked[0] = secrets.choice(string.ascii_uppercase)
        if digits and not any(c in string.digits for c in picked):
            picked[1] = secrets.choice(string.digits)
        if symbols and not any(c in "!@#$%&*+-_?" for c in picked):
            picked[2] = secrets.choice("!@#$%&*+-_?")
        return "".join(picked)

    @staticmethod
    def totp(seed, at=None):
        """Return the current six-digit TOTP code for a base32 secret."""
        seed = str(seed or "").replace(" ", "").upper()
        try:
            key = base64.b32decode(seed + "=" * ((8 - len(seed) % 8) % 8))
        except Exception:
            return "------"
        counter = int((time.time() if at is None else at) // 30)
        digest = hmac.new(key, struct.pack(">Q", counter), hashlib.sha1).digest()
        offset = digest[-1] & 0x0F
        value = struct.unpack(">I", digest[offset : offset + 4])[0] & 0x7FFFFFFF
        return f"{value % 1000000:06d}"
