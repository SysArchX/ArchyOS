"""Manifest v1/v2 schema shared by the Store, the launcher and permissions.

v1 manifests are plain metadata dictionaries (id/name/icon/...).  v2 adds
``version``, ``permissions``, ``dependencies``, ``changelog``, ``minOsVersion``
and optional ``capabilities``.  Every field is type-checked here so the same
rules apply to the hosted catalog and to a downloaded package.
"""

from __future__ import annotations

import re

from .permissions import CAPABILITIES, CAPABILITY_TOKENS
from .securefs import valid_app_id

MANIFEST_VERSION = 2

SEMVER_RE = re.compile(
    r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)"
    r"(?:[-+][0-9A-Za-z][0-9A-Za-z.-]{0,31})?$"
)
LEGACY_VERSION_RE = re.compile(r"^\d+(?:\.\d+){0,3}$")
MIN_OS_RE = re.compile(r"^[0-9A-Za-z][0-9A-Za-z ._+-]{0,39}$")
FIELDS = (
    "version",
    "permissions",
    "dependencies",
    "changelog",
    "minOsVersion",
    "capabilities",
)


class ManifestError(ValueError):
    """Raised when a v2 manifest/catalog entry fails schema validation."""


def manifest_schema(raw: object) -> int:
    """Read the declared schema, defaulting to 1 for legacy manifests."""
    if not isinstance(raw, dict):
        return 1
    value = raw.get(
        "manifestVersion", raw.get("manifest_version", raw.get("schema", 1))
    )
    try:
        schema = int(value)
    except (TypeError, ValueError):
        return 1
    return max(1, schema)


def clean_version(value: object, strict: bool = True) -> str:
    text = str(value or "").strip()[:32]
    if SEMVER_RE.fullmatch(text):
        return text
    if not strict and LEGACY_VERSION_RE.fullmatch(text):
        return text
    return ""


def clean_string_list(
    value: object,
    *,
    limit: int = 32,
    allowed: object = None,
    strict: bool = False,
) -> list[str]:
    """Return a de-duplicated list of validated strings."""
    if value is None:
        return []
    if isinstance(value, str):
        values = [value]
    elif isinstance(value, (list, tuple, set, frozenset)):
        values = list(value)
    else:
        if strict:
            raise ManifestError("lista de strings invalida")
        return []
    cleaned: list[str] = []
    for item in values:
        if not isinstance(item, str):
            if strict:
                raise ManifestError("item da lista nao e string")
            continue
        text = item.strip()[:64]
        if not text:
            if strict:
                raise ManifestError("item vazio na lista")
            continue
        if allowed is not None and text.lower() not in allowed:
            if strict:
                raise ManifestError(f"valor desconhecido: {text}")
            continue
        if text not in cleaned:
            cleaned.append(text)
        if len(cleaned) >= limit:
            break
    return cleaned


def clean_v2_fields(raw: object, strict: bool = False) -> dict:
    """Validate only the fields introduced by manifest/catalog v2."""
    if not isinstance(raw, dict):
        if strict:
            raise ManifestError("manifesto nao e um objeto")
        return {}
    result: dict = {}

    if "version" in raw:
        version = clean_version(raw.get("version"), strict)
        if strict and not version:
            raise ManifestError("versao semver invalida")
        if version:
            result["version"] = version

    if "changelog" in raw:
        value = raw.get("changelog")
        if not isinstance(value, str):
            if strict:
                raise ManifestError("changelog deve ser texto")
        else:
            result["changelog"] = value[:4000]

    if "minOsVersion" in raw:
        value = str(raw.get("minOsVersion") or "").strip()
        if not MIN_OS_RE.fullmatch(value):
            if strict:
                raise ManifestError("minOsVersion invalida")
        else:
            result["minOsVersion"] = value

    if "permissions" in raw:
        result["permissions"] = clean_string_list(
            raw.get("permissions"), allowed=CAPABILITIES, strict=strict
        )

    if "capabilities" in raw:
        result["capabilities"] = clean_string_list(
            raw.get("capabilities"), allowed=CAPABILITY_TOKENS, strict=strict
        )

    if "dependencies" in raw:
        dependencies = clean_string_list(raw.get("dependencies"), strict=strict)
        valid = [item for item in dependencies if valid_app_id(item)]
        if strict and len(valid) != len(dependencies):
            raise ManifestError("dependencia invalida")
        result["dependencies"] = valid

    return result


def clean_manifest(raw: object, app_id: str = "", strict: bool | None = None) -> dict | None:
    """Normalise an installed/package manifest, or reject it when invalid.

    ``strict=None`` follows the declared schema: v1 is lenient, v2 validates
    every new field.  A v2 manifest without a valid semver version is rejected.
    """
    if not isinstance(raw, dict):
        return None
    schema = manifest_schema(raw)
    if schema > MANIFEST_VERSION:
        return None
    if strict is None:
        strict = schema >= 2

    declared_id = raw.get("id")
    if declared_id is not None and not valid_app_id(declared_id):
        return None
    if app_id:
        if not valid_app_id(app_id):
            return None
        if declared_id is not None and declared_id != app_id:
            return None
    else:
        app_id = str(declared_id or "")

    try:
        cleaned = clean_v2_fields(raw, strict=strict)
    except ManifestError:
        return None
    if strict and not cleaned.get("version"):
        return None
    cleaned["id"] = app_id
    return cleaned


def default_manifest(app_id: str = "") -> dict:
    return {
        "id": app_id,
        "version": "1.0.0",
        "permissions": [],
        "dependencies": [],
        "changelog": "",
        "minOsVersion": "1.0.0",
        "capabilities": [],
    }


def _merge_list(primary: object, secondary: object, allowed: object = None) -> list[str]:
    values = clean_string_list(primary, allowed=allowed)
    values += clean_string_list(secondary, allowed=allowed)
    return list(dict.fromkeys(values))


def merge_manifest(
    installed: object,
    catalog: object,
    app_id: str = "",
    installed_version: str = "",
) -> dict:
    """Merge the installed manifest with the validated catalog metadata."""
    result = default_manifest(str(app_id))
    catalog_fields = clean_v2_fields(catalog, strict=False)
    installed_fields = clean_manifest(installed, app_id=str(app_id), strict=False) or {}

    result["version"] = (
        installed_fields.get("version")
        or catalog_fields.get("version")
        or clean_version(installed_version, strict=False)
        or result["version"]
    )
    result["permissions"] = _merge_list(
        installed_fields.get("permissions"),
        catalog_fields.get("permissions"),
        allowed=CAPABILITIES,
    )
    result["capabilities"] = _merge_list(
        installed_fields.get("capabilities"),
        catalog_fields.get("capabilities"),
        allowed=CAPABILITY_TOKENS,
    )
    result["dependencies"] = _merge_list(
        installed_fields.get("dependencies"), catalog_fields.get("dependencies")
    )
    result["changelog"] = (
        installed_fields.get("changelog") or catalog_fields.get("changelog") or ""
    )
    result["minOsVersion"] = (
        installed_fields.get("minOsVersion") or catalog_fields.get("minOsVersion") or "1.0.0"
    )
    if valid_app_id(app_id):
        result["id"] = app_id
    return result
