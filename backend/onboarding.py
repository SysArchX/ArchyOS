"""First-run onboarding: Wi-Fi, timezone, device name, PIN and cloud opt-in.

The payload is validated before anything is applied.  Every step is independent:
a failed command or credential change is reported in the result but never
aborts the remaining steps or the atomic config write.
"""

from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import subprocess

from .securefs import atomic_write_json

STEPS = ("wifi", "timezone", "deviceName", "pin", "cloud")
SSID_RE = re.compile(r"^[\w .@#-]{1,32}$", re.UNICODE)
PASSWORD_RE = re.compile(r"^[^\x00-\x1f\x7f\"'\\;$|`]{8,63}$")
TIMEZONE_RE = re.compile(r"^[A-Za-z0-9_+-]{1,40}(?:/[A-Za-z0-9_+-]{1,40}){0,3}$")
DEVICE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9-]{0,30}$")


def is_complete(config) -> bool:
    return bool(config is not None and config.get("onboarding_complete", False))


def normalize(payload: object) -> tuple[dict, list[str]]:
    """Return the cleaned onboarding config and a list of validation errors."""
    if isinstance(payload, str):
        try:
            payload = json.loads(payload)
        except (TypeError, ValueError) as exc:
            return {}, [f"JSON de configuracao invalido: {exc}"]
    if not isinstance(payload, dict):
        return {}, ["Configuracao de onboarding invalida"]

    cleaned = {"wifi": None, "timezone": "", "deviceName": "", "pin": "", "cloud": False}
    errors: list[str] = []

    wifi = payload.get("wifi")
    if wifi is not None:
        if not isinstance(wifi, dict):
            errors.append("Wi-Fi invalido")
        else:
            ssid = str(wifi.get("ssid") or "").strip()
            password = str(wifi.get("password") or "")
            if not SSID_RE.fullmatch(ssid):
                errors.append("SSID invalido")
            if password and not PASSWORD_RE.fullmatch(password):
                errors.append("Senha de Wi-Fi invalida")
            cleaned["wifi"] = {"ssid": ssid, "password": password}

    timezone = str(payload.get("timezone") or "").strip()
    if timezone and not TIMEZONE_RE.fullmatch(timezone):
        errors.append("Fuso horario invalido")
    else:
        cleaned["timezone"] = timezone

    device = str(payload.get("deviceName") or "").strip()
    if device and not DEVICE_RE.fullmatch(device):
        errors.append("Nome do dispositivo invalido")
    else:
        cleaned["deviceName"] = device

    pin = str(payload.get("pin") or "").strip()
    if pin and not re.fullmatch(r"\d{4}", pin):
        errors.append("PIN deve ter 4 digitos")
    else:
        cleaned["pin"] = pin

    cleaned["cloud"] = bool(payload.get("cloud", False))
    return cleaned, errors


def _run_optional(argv: list[str]) -> bool:
    """Run a host command when available; safe simulation when it is not."""
    if os.name == "nt":
        return True
    if not shutil.which(argv[0]):
        return False
    try:
        result = subprocess.run(
            argv,
            timeout=15,
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return result.returncode == 0
    except Exception:
        return False


def set_timezone(value: str) -> bool:
    return _run_optional(["timedatectl", "set-timezone", str(value)])


def set_device_name(value: str) -> bool:
    return _run_optional(["hostnamectl", "set-hostname", str(value)])


def apply(
    config,
    payload: dict,
    *,
    connect_wifi=None,
    apply_pin=None,
    set_timezone=None,
    set_hostname=None,
    cloud_backup=None,
) -> dict:
    """Apply each configured step and write the final state atomically."""
    results = {step: True for step in STEPS}

    def attempt(step: str, callback):
        try:
            results[step] = bool(callback())
        except Exception:
            results[step] = False

    wifi = payload.get("wifi")
    if wifi and connect_wifi is not None:
        attempt("wifi", lambda: connect_wifi(wifi["ssid"], wifi["password"])[0])

    timezone = payload.get("timezone", "")
    if timezone:
        if set_timezone is not None:
            attempt("timezone", lambda: set_timezone(timezone))
        else:
            results["timezone"] = _run_optional(["timedatectl", "set-timezone", timezone])

    device = payload.get("deviceName", "")
    if device:
        if set_hostname is not None:
            attempt("deviceName", lambda: set_hostname(device))
        else:
            results["deviceName"] = _run_optional(["hostnamectl", "set-hostname", device])

    pin = payload.get("pin", "")
    if pin and apply_pin is not None:
        attempt("pin", lambda: apply_pin(pin))

    if payload.get("cloud") and cloud_backup is not None:
        attempt("cloud", cloud_backup)

    if config is not None:
        try:
            if wifi:
                config.set("onboarding_wifi", {"ssid": wifi["ssid"]}, persist=False)
            if timezone:
                config.set("device_timezone", timezone, persist=False)
            if device:
                config.set("device_name", device, persist=False)
            config.set("onboarding_cloud", bool(payload.get("cloud")), persist=False)
            config.set("onboarding_steps", dict(results), persist=False)
            config.set("onboarding_complete", True, persist=False)
            atomic_write_json(pathlib.Path(config.path), config.data, mode=0o600)
        except OSError:
            results["config"] = False

    return results
