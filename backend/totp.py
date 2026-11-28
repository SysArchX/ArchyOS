"""otpauth:// parsing and RFC 6238 TOTP generation for the encrypted vault."""

from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import struct
import time
import urllib.parse

from .vault import Vault

PREFIX = "totp:"
ALGORITHMS = {"SHA1": hashlib.sha1, "SHA256": hashlib.sha256, "SHA512": hashlib.sha512}


def parse_otpauth(uri):
    """Normalize an ``otpauth://totp/`` URI or a raw base32 setup key.

    Providers such as Google show a plain base32 "setup key" next to the QR
    code.  Authenticator apps accept it directly, so ArchyOS does too: the
    standard TOTP defaults (6 digits, 30 seconds, SHA-1) are used when the
    input has no URI parameters.
    """
    raw = str(uri or "").strip()
    if not raw.lower().startswith("otpauth://totp/"):
        secret = raw.replace(" ", "").replace("-", "").upper().rstrip("=")
        if not 8 <= len(secret) <= 256:
            raise ValueError("Chave TOTP invalida (use a URI ou a chave base32)")
        try:
            padded = secret + "=" * ((8 - len(secret) % 8) % 8)
            if not base64.b32decode(padded, casefold=False):
                raise ValueError("Chave vazia")
        except (binascii.Error, ValueError) as exc:
            raise ValueError("Chave base32 invalida") from exc
        return {
            "label": "Conta TOTP",
            "account": "Conta",
            "issuer": "TOTP",
            "secret": secret,
            "digits": 6,
            "period": 30,
            "algorithm": "SHA1",
        }
    parsed = urllib.parse.urlsplit(raw)
    label = urllib.parse.unquote(parsed.path.lstrip("/"))
    query = urllib.parse.parse_qs(parsed.query, keep_blank_values=False)
    secret = str(query.get("secret", [""])[0] or "").replace(" ", "").upper()
    if not secret or len(secret) > 256:
        raise ValueError("Segredo ausente")
    try:
        padded = secret + "=" * ((8 - len(secret) % 8) % 8)
        key = base64.b32decode(padded, casefold=False)
    except (binascii.Error, ValueError) as exc:
        raise ValueError("Segredo base32 invalido") from exc
    if not key:
        raise ValueError("Segredo vazio")
    digits = int(query.get("digits", ["6"])[0] or 6)
    if digits not in (6, 8):
        raise ValueError("Dígitos invalidos")
    period = int(query.get("period", ["30"])[0] or 30)
    if not 15 <= period <= 120:
        raise ValueError("Período invalido")
    algorithm = str(query.get("algorithm", ["SHA1"])[0] or "SHA1").upper()
    if algorithm not in ALGORITHMS:
        raise ValueError("Algoritmo invalido")
    issuer = str(query.get("issuer", [""])[0] or "")
    if not issuer and ":" in label:
        issuer = label.split(":", 1)[0]
    account = label.split(":", 1)[1] if ":" in label else label
    return {
        "label": label[:240],
        "account": account[:240],
        "issuer": issuer[:120],
        "secret": secret,
        "digits": digits,
        "period": period,
        "algorithm": algorithm,
    }


def totp(secret, *, digits=6, period=30, algorithm="SHA1", at=None):
    """RFC 6238 code for a base32 secret."""
    value = str(secret or "").replace(" ", "").upper()
    try:
        padded = value + "=" * ((8 - len(value) % 8) % 8)
        key = base64.b32decode(padded, casefold=False)
    except (binascii.Error, ValueError):
        return "------"
    digest_fn = ALGORITHMS.get(str(algorithm or "SHA1").upper(), hashlib.sha1)
    counter = int((time.time() if at is None else at) // int(period or 30))
    digest = hmac.new(key, struct.pack(">Q", counter), digest_fn).digest()
    offset = digest[-1] & 0x0F
    binary = struct.unpack(">I", digest[offset:offset + 4])[0] & 0x7FFFFFFF
    return f"{binary % (10 ** int(digits)):0{int(digits)}d}"


class TotpService:
    def __init__(self, vault: Vault):
        self.vault = vault
        self.message = ""

    def _entries(self):
        if not self.vault.is_unlocked:
            return []
        return [entry for entry in self.vault.entries if str(entry.get("otp", "")).startswith(PREFIX)]

    def accounts(self):
        return [
            {
                "id": entry["id"],
                "issuer": str(entry.get("title", ""))[:120],
                "label": str(entry.get("login", ""))[:240],
            }
            for entry in self._entries()
        ]

    def add(self, uri):
        try:
            account = parse_otpauth(uri)
        except (ValueError, TypeError) as exc:
            self.message = str(exc)[:140]
            return False
        if not self.vault.is_unlocked:
            self.message = "Desbloqueie o cofre para adicionar contas"
            return False
        params = f"{account['digits']}:{account['period']}:{account['algorithm']}"
        entry_id = self.vault.add(
            account["issuer"] or "TOTP",
            account["label"],
            account["secret"],
            f"{PREFIX}{params}",
        )
        if not entry_id:
            return False
        self.message = f"Conta TOTP adicionada · {account['issuer'] or account['label']}"
        return True

    def remove(self, account_id):
        if not self.vault.is_unlocked:
            return False
        if not any(entry["id"] == str(account_id) for entry in self._entries()):
            return False
        self.message = "Conta TOTP removida"
        return self.vault.remove(account_id)

    def code(self, account_id):
        entry = next((item for item in self._entries() if item["id"] == str(account_id)), None)
        if entry is None:
            return "------"
        parts = str(entry.get("otp", ""))[len(PREFIX):].split(":")
        digits = int(parts[0]) if len(parts) > 0 and parts[0].isdigit() else 6
        period = int(parts[1]) if len(parts) > 1 and parts[1].isdigit() else 30
        algorithm = parts[2] if len(parts) > 2 and parts[2] in ALGORITHMS else "SHA1"
        return totp(entry.get("secret", ""), digits=digits, period=period, algorithm=algorithm)

    def status(self):
        return {"count": len(self._entries()), "message": self.message}
