"""One-time recovery codes sealed inside the encrypted credential vault."""

from __future__ import annotations

import hashlib
import hmac
import secrets
import string

from .vault import Vault

PREFIX = "recovery:"
USED_PREFIX = "recovery-used:"
COUNT = 10
ALPHABET = string.ascii_uppercase.replace("O", "").replace("I", "") + "23456789"


def _normalize(code):
    return "".join(char for char in str(code or "").upper() if char.isalnum())


def _digest(code, salt):
    return hashlib.sha256(f"{salt}:{_normalize(code)}".encode("utf-8")).hexdigest()


def new_code():
    group = lambda: "".join(secrets.choice(ALPHABET) for _ in range(4))
    return "-".join(group() for _ in range(3))


class RecoveryService:
    """Codes are stored only as salted hashes; plaintext lives in memory."""

    def __init__(self, vault: Vault):
        self.vault = vault
        self._plain = {}
        self.message = ""

    def _entries(self, used=False):
        if not self.vault.is_unlocked:
            return []
        prefix = USED_PREFIX if used else PREFIX
        return [
            entry for entry in self.vault.entries
            if str(entry.get("otp", "")).startswith(prefix)
        ]

    def codes(self):
        unused = self._entries()
        return [
            {
                "id": entry["id"],
                "index": int(entry.get("login", "0") or 0) + 1,
                "used": False,
                "code": self._plain.get(entry["id"], ""),
                "masked": "••••-••••-••••",
            }
            for entry in sorted(unused, key=lambda item: str(item.get("login", "")))
        ]

    def regenerate(self, count=COUNT):
        if not self.vault.is_unlocked:
            self.message = "Desbloqueie o cofre para gerar códigos"
            return False
        total = max(4, min(20, int(count or COUNT)))
        for entry in self._entries() + self._entries(used=True):
            self.vault.remove(entry["id"])
        self._plain = {}
        codes = []
        for index in range(total):
            code = new_code()
            salt = secrets.token_hex(8)
            entry_id = self.vault.add(
                "Código de recuperação",
                str(index),
                _digest(code, salt),
                f"{PREFIX}{salt}",
            )
            if not entry_id:
                self.message = "Falha ao salvar os códigos no cofre"
                return False
            self._plain[entry_id] = code
            codes.append({"id": entry_id, "index": index + 1, "code": code})
        self.message = f"{total} códigos de recuperação gerados"
        return True

    def redeem(self, code):
        if not self.vault.is_unlocked:
            self.message = "Desbloqueie o cofre para resgatar um código"
            return False
        normalized = _normalize(code)
        if len(normalized) != 12:
            self.message = "Código invalido"
            return False
        for entry in self._entries():
            salt = str(entry.get("otp", ""))[len(PREFIX):]
            stored = str(entry.get("secret", ""))
            if hmac.compare_digest(stored, _digest(normalized, salt)):
                self.vault.update(
                    entry["id"],
                    otp=f"{USED_PREFIX}{salt}",
                    secret="used",
                )
                self._plain.pop(entry["id"], None)
                self.message = "Código de recuperação validado"
                return True
        self.message = "Código não encontrado ou já utilizado"
        return False

    def status(self):
        return {
            "total": len(self._entries()) + len(self._entries(used=True)),
            "unused": len(self._entries()),
            "availableInSession": len(self._plain),
            "message": self.message,
        }
