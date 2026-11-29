"""Capability table and per-app permission checks.

Built-in shell apps are fully trusted.  Hosted Store apps only receive the
capabilities explicitly declared in their installed manifest (v2) or in the
validated catalog entry.  A missing declaration grants nothing, so a hosted app
cannot reach the filesystem, network, vault or power controls by default.
"""

from __future__ import annotations

import pathlib

from .config import APP_DIR, DATA_DIR
from .securefs import read_json, valid_app_id

APPS_ROOT = APP_DIR / "apps"

CAPABILITIES = frozenset(
    {
        "files",
        "network",
        "terminal",
        "cloud",
        "vault",
        "system",
        "store",
        "settings",
        "camera",
        "media",
    }
)

# Fine-grained tokens advertised by hosted packages, derived from the coarse
# permissions above by store/apps_data.py.  They are informational for the UI:
# check() still grants by coarse permission, so a manifest is valid when it
# declares tokens from this table and permissions from CAPABILITIES.
CAPABILITY_TOKENS = frozenset(
    {
        "files.read",
        "files.write",
        "network.http",
        "vault.secrets",
        "vault.totp",
        "terminal.spawn",
        "media.playback",
        "camera.capture",
        "system.packages",
        "store.catalog",
    }
)

# The shell itself and every factory app are part of the trusted computing
# base.  Native .desktop entries are launched through the command allowlist and
# are represented as "shell" rather than as untrusted hosted packages.
TRUSTED_IDS = frozenset(
    {
        "monitor",
        "files",
        "terminal",
        "wifi",
        "notes",
        "settings",
        "energy",
        "store",
        "shell",
        "system",
        "launcher",
    }
)

_CATALOG_CACHE = DATA_DIR / "store" / "catalog.json"


def is_trusted(app_id: object) -> bool:
    """True for the shell, factory apps and native allowlisted apps."""
    text = str(app_id or "")
    return text in TRUSTED_IDS or text.startswith("ext:")


def normalize_capabilities(value: object) -> frozenset[str]:
    """Keep known capability names only, tolerating v1 string lists."""
    if isinstance(value, str):
        values = [value]
    elif isinstance(value, (list, tuple, set, frozenset)):
        values = list(value)
    else:
        return frozenset()
    return frozenset(
        str(item).strip().lower()
        for item in values
        if isinstance(item, str) and str(item).strip().lower() in CAPABILITIES
    )


def _catalog_permissions(app_id: str, catalog: object = None) -> frozenset[str]:
    entries = catalog
    if entries is None:
        raw, ok = read_json(_CATALOG_CACHE, None)
        entries = raw if ok else None
    if isinstance(entries, dict):
        entries = entries.get("apps", entries.get("catalog"))
    if not isinstance(entries, (list, tuple)):
        return frozenset()
    for entry in entries:
        if not isinstance(entry, dict) or entry.get("id") != app_id:
            continue
        granted = normalize_capabilities(entry.get("permissions"))
        granted |= normalize_capabilities(entry.get("capabilities"))
        return granted
    return frozenset()


def permissions_for(
    app_id: object,
    apps_root: pathlib.Path | str = APPS_ROOT,
    catalog: object = None,
) -> frozenset[str]:
    """Return the effective capabilities granted to *app_id*.

    The installed manifest is authoritative.  Catalog metadata is a fallback
    for packages whose manifest is still v1 and has no ``permissions`` field.
    """
    if not valid_app_id(app_id):
        return frozenset()
    if is_trusted(app_id):
        return frozenset(CAPABILITIES)

    granted: set[str] = set()
    root = pathlib.Path(apps_root)
    manifest_path = root / str(app_id) / "manifest.json"
    raw, ok = read_json(manifest_path, None)
    if ok and isinstance(raw, dict):
        granted.update(normalize_capabilities(raw.get("permissions")))
        granted.update(normalize_capabilities(raw.get("capabilities")))
    granted.update(_catalog_permissions(str(app_id), catalog))
    return frozenset(granted)


def check(
    app_id: object,
    capability: object,
    apps_root: pathlib.Path | str = APPS_ROOT,
    catalog: object = None,
) -> bool:
    """Whether the currently focused app may use *capability*.

    An empty app id means the system UI itself is driving the action; that is
    allowed.  Unknown capability names are always denied.
    """
    cap = str(capability or "").strip().lower()
    if cap not in CAPABILITIES:
        return False
    if not str(app_id or ""):
        return True
    if is_trusted(app_id):
        return True
    return cap in permissions_for(app_id, apps_root, catalog)
