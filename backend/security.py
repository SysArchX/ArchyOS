import hashlib
import hmac
import secrets

PREFIX = "sha256"


def hash_secret(secret):
    """Return ``sha256$<salt>$<digest>`` for a PIN or password."""
    salt = secrets.token_hex(12)
    digest = hashlib.sha256((salt + str(secret)).encode("utf-8")).hexdigest()
    return f"{PREFIX}${salt}${digest}"


def verify_secret(secret, stored):
    if not stored:
        return False
    try:
        prefix, salt, digest = str(stored).split("$", 2)
    except ValueError:
        return False
    if prefix != PREFIX:
        return False
    candidate = hashlib.sha256((salt + str(secret)).encode("utf-8")).hexdigest()
    return hmac.compare_digest(candidate, digest)
