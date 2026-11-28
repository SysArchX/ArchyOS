"""Credential hashing, authenticated encryption and login throttling.

The shell runs as root, so anything that can unlock the vault or grant access to
secrets must not be stored in plain text and must not be guessable at high
speed.  AES-GCM is used when ``cryptography`` is installed; otherwise an
HMAC-SHA256 Encrypt-then-MAC stream is used as a dependency-free fallback.
"""

from __future__ import annotations

import hashlib
import hmac
import os
import secrets
import time

try:  # optional on small images
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
except Exception:  # pragma: no cover - depends on the target image
    AESGCM = None

PREFIX = "pbkdf2"
LEGACY_PREFIX = "sha256"
ITERATIONS = 210_000
SALT_BYTES = 16

_MAGIC_AES = b"AGCM1"
_MAGIC_HMAC = b"AHMC1"


def hash_secret(secret):
    """Return ``pbkdf2$<iterations>$<salt>$<digest>`` for a PIN or password."""
    salt = secrets.token_hex(SALT_BYTES)
    digest = hashlib.pbkdf2_hmac(
        "sha256", str(secret).encode("utf-8"), bytes.fromhex(salt), ITERATIONS
    ).hex()
    return f"{PREFIX}${ITERATIONS}${salt}${digest}"


def verify_secret(secret, stored):
    if not stored:
        return False
    parts = str(stored).split("$")
    try:
        if parts[0] == PREFIX and len(parts) == 4:
            iterations = int(parts[1])
            if not 10_000 <= iterations <= 5_000_000:
                return False
            salt = bytes.fromhex(parts[2])
            if len(salt) < SALT_BYTES:
                return False
            candidate = hashlib.pbkdf2_hmac(
                "sha256", str(secret).encode("utf-8"), salt, iterations
            ).hex()
            return hmac.compare_digest(candidate, parts[3])
        if parts[0] == LEGACY_PREFIX and len(parts) == 3:
            candidate = hashlib.sha256(
                (parts[1] + str(secret)).encode("utf-8")
            ).hexdigest()
            return hmac.compare_digest(candidate, parts[2])
    except (ValueError, TypeError):
        return False
    return False


def derive_key(secret, salt, iterations=ITERATIONS, length=32):
    """Derive a symmetric key from a credential using PBKDF2-HMAC-SHA256."""
    if isinstance(salt, str):
        salt = bytes.fromhex(salt)
    if not isinstance(salt, (bytes, bytearray)) or len(salt) < 8:
        raise ValueError("salt invalido")
    iterations = max(10_000, min(5_000_000, int(iterations)))
    return hashlib.pbkdf2_hmac(
        "sha256", str(secret).encode("utf-8"), bytes(salt), iterations, dklen=length
    )


def _stream(key, nonce, size):
    output = bytearray()
    counter = 0
    while len(output) < size:
        output += hmac.new(
            key, nonce + counter.to_bytes(8, "big"), hashlib.sha256
        ).digest()
        counter += 1
    return bytes(output[:size])


def encrypt_bytes(data, key):
    """Return an authenticated ciphertext for *data* under *key*."""
    data = bytes(data)
    if len(key) != 32:
        raise ValueError("chave invalida")
    if AESGCM is not None:
        nonce = os.urandom(12)
        return _MAGIC_AES + nonce + AESGCM(key).encrypt(nonce, data, None)
    nonce = os.urandom(16)
    enc_key = hmac.new(key, b"archy-enc", hashlib.sha256).digest()
    mac_key = hmac.new(key, b"archy-mac", hashlib.sha256).digest()
    body = _MAGIC_HMAC + nonce
    cipher = bytes(a ^ b for a, b in zip(data, _stream(enc_key, nonce, len(data))))
    tag = hmac.new(mac_key, body + cipher, hashlib.sha256).digest()
    return body + tag + cipher


def decrypt_bytes(blob, key):
    """Reverse :func:`encrypt_bytes`, raising ``ValueError`` on tampering."""
    blob = bytes(blob)
    if len(key) != 32:
        raise ValueError("chave invalida")
    if blob.startswith(_MAGIC_AES):
        if AESGCM is None:
            raise ValueError("AES-GCM indisponivel neste dispositivo")
        nonce, cipher = blob[5:17], blob[17:]
        try:
            return AESGCM(key).decrypt(nonce, cipher, None)
        except Exception as exc:
            raise ValueError("ciphertext invalido") from exc
    if blob.startswith(_MAGIC_HMAC):
        nonce, tag, cipher = blob[5:21], blob[21:53], blob[53:]
        if len(tag) != 32:
            raise ValueError("ciphertext invalido")
        mac_key = hmac.new(key, b"archy-mac", hashlib.sha256).digest()
        expected = hmac.new(mac_key, blob[:21] + cipher, hashlib.sha256).digest()
        if not hmac.compare_digest(expected, tag):
            raise ValueError("ciphertext invalido")
        enc_key = hmac.new(key, b"archy-enc", hashlib.sha256).digest()
        return bytes(a ^ b for a, b in zip(cipher, _stream(enc_key, nonce, len(cipher))))
    raise ValueError("formato de ciphertext desconhecido")


class RateLimiter:
    """Exponential backoff for failed credential attempts."""

    def __init__(self, max_failures=3, base_delay=2.0, max_delay=60.0):
        self.max_failures = max(1, int(max_failures))
        self.base_delay = float(base_delay)
        self.max_delay = float(max_delay)
        self.failures = 0
        self.locked_until = 0.0

    def remaining(self):
        return max(0.0, self.locked_until - time.monotonic())

    def is_locked(self):
        return self.remaining() > 0

    def check(self):
        """Raise ``RuntimeError`` while throttled."""
        remaining = self.remaining()
        if remaining > 0:
            raise RuntimeError(f"Tente novamente em {int(remaining + 0.999)}s")
        return True

    def record_failure(self):
        self.failures += 1
        delay = min(
            self.max_delay, self.base_delay * (2 ** min(self.failures - 1, 8))
        )
        self.locked_until = time.monotonic() + delay
        return delay

    def record_success(self):
        self.failures = 0
        self.locked_until = 0.0
