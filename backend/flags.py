"""Feature flags merged from config.json over safe defaults."""

from __future__ import annotations

ALIASES = {
    "cloud": "enableCloud",
    "storeUpdates": "enableStoreUpdates",
    "widgets": "enableWidgets",
    "safeMode": "enableSafeMode",
    "onboarding": "enableOnboarding",
    "ecoMode": "enableEcoMode",
    "externalApps": "enableExternalApps",
    "telemetry": "enableTelemetry",
    "uiUpdates": "enableUiUpdates",
}

DEFAULTS = {
    "enableCloud": True,
    "enableStoreUpdates": True,
    "enableWidgets": True,
    "enableSafeMode": True,
    "enableOnboarding": True,
    "enableEcoMode": True,
    "enableExternalApps": True,
    "enableTelemetry": False,
    "enablePenGestures": True,
    "enableOfflineCache": True,
    "enableAutomations": True,
    "enableAlerts": True,
    "enableUiUpdates": True,
}


def load(config) -> dict:
    """Return a complete flag set; unknown or corrupt keys are discarded."""
    result = dict(DEFAULTS)
    raw = config.get("feature_flags", {}) if config is not None else {}
    if isinstance(raw, dict):
        for key, value in raw.items():
            if key in result:
                result[key] = bool(value)
    if config is not None:
        for key in result:
            if key in config.data:
                result[key] = bool(config.get(key))
    return result


def resolve_name(name: object) -> str:
    key = str(name or "").strip()
    return ALIASES.get(key, key)


def enabled(name: object, flags: dict | None = None) -> bool:
    key = resolve_name(name)
    if key not in DEFAULTS:
        return False
    if flags is not None and key in flags:
        return bool(flags[key])
    return bool(DEFAULTS[key])


def set_flag(config, name: object, value: object) -> bool:
    """Persist one flag atomically through Config.save()."""
    key = resolve_name(name)
    if key not in DEFAULTS:
        return False
    flags = load(config)
    flags[key] = bool(value)
    config.set("feature_flags", flags)
    return True
