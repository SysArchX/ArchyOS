"""Safe Mode flag and allowlisted reboot request.

On the appliance the flag lives at /boot/archyos-safe; on the Windows simulator
(or when /boot is not writable) config.json carries the same state.  Reboot is
only ever requested through an explicit argv list, never a shell.
"""

from __future__ import annotations

import os
import pathlib
import shutil
import subprocess

CONFIG_KEY = "safe_mode"
BOOT_FLAG = pathlib.Path("/boot/archyos-safe")


def is_active(config=None) -> bool:
    if config is not None and bool(config.get(CONFIG_KEY, False)):
        return True
    try:
        return BOOT_FLAG.exists()
    except OSError:
        return False


def enable(config=None) -> bool:
    """Create the boot flag when possible and always persist the config copy."""
    created = False
    try:
        BOOT_FLAG.touch(exist_ok=True)
        created = BOOT_FLAG.exists()
    except OSError:
        pass
    if config is not None:
        config.set(CONFIG_KEY, True)
    return created or config is not None


def disable(config=None) -> bool:
    try:
        BOOT_FLAG.unlink(missing_ok=True)
    except OSError:
        pass
    if config is not None:
        config.set(CONFIG_KEY, False)
        return True
    return not BOOT_FLAG.exists()


def reboot() -> tuple[bool, str]:
    """Request a reboot on Linux; only simulate it elsewhere."""
    if os.name == "nt":
        return False, "reboot simulado"
    if not shutil.which("systemctl"):
        return False, "systemctl indisponivel"
    try:
        result = subprocess.run(
            ["systemctl", "reboot"],
            timeout=10,
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return result.returncode == 0, f"systemctl retornou {result.returncode}"
    except Exception as exc:
        return False, str(exc)[:120]
