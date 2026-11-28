#!/usr/bin/env python3
"""Local integration gate after the full ArchyOS hardening pass.

Run from anywhere: python tools/verify_integration.py
"""

from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
PY = sys.executable


def run(args: list[str], **kwargs) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        cwd=ROOT,
        text=True,
        capture_output=True,
        **kwargs,
    )


def check_qml() -> list[str]:
    """Compile every QML file without running it, so syntax errors fail early."""
    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    try:
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQml import QQmlComponent, QQmlEngine
    except Exception as exc:  # pragma: no cover - environment dependent
        return [f"PySide6 unavailable: {exc}"]

    app = QGuiApplication.instance() or QGuiApplication([])
    engine = QQmlEngine()
    paths = [ROOT / "Main.qml"]
    # store_templates contain @@PLACEHOLDER@@ tokens and are compiled after
    # rendering by store/build_packages.py, not as standalone QML files.
    for folder in ("apps", "ui"):
        paths.extend(sorted((ROOT / folder).rglob("*.qml")))

    failures: list[str] = []
    for path in paths:
        component = QQmlComponent(engine, str(path))
        if component.status() != QQmlComponent.Status.Ready:
            message = component.errorString().strip().replace("\n", " ")[:200]
            failures.append(f"{path.relative_to(ROOT)}: {message}")
    return failures


def main() -> int:
    failures: list[str] = []

    compile_targets = [ROOT / "main.py", ROOT / "backend", ROOT / "store"]
    result = run([PY, "-m", "compileall", "-q", *map(str, compile_targets)])
    print("compileall", "OK" if result.returncode == 0 else "FAIL")
    if result.returncode:
        failures.append(result.stderr.strip() or "compileall failed")

    result = run([PY, "-m", "unittest", "discover", "-s", str(ROOT / "tests")])
    print("unittest", "OK" if result.returncode == 0 else "FAIL")
    if result.returncode:
        failures.append(result.stderr.strip() or "unittest failed")

    qml_failures = check_qml()
    print("qml", "OK" if not qml_failures else "FAIL", qml_failures)
    if qml_failures:
        failures.extend(qml_failures)

    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    result = run([PY, str(ROOT / "main.py"), "--selftest"], env=env)
    print("selftest", "OK" if result.returncode == 0 else "FAIL")
    if result.stdout.strip():
        print(result.stdout.strip())
    if result.returncode:
        failures.append(result.stderr.strip() or result.stdout.strip() or "selftest failed")
    elif result.stderr.strip():
        print("selftest stderr:", result.stderr.strip())

    catalog = json.loads((ROOT / "store" / "catalog.json").read_text(encoding="utf-8"))
    entries = catalog.get("apps", []) if isinstance(catalog, dict) else catalog
    icon_qml = (ROOT / "ui" / "Icon.qml").read_text(encoding="utf-8")
    valid_icons = set(re.findall(r'n\s*===\s*"([^"]+)"', icon_qml))
    missing = [
        entry.get("id")
        for entry in entries
        if not entry.get("description")
        or not entry.get("icon")
        or entry.get("icon") not in valid_icons
    ]
    expected_apps = int(os.environ.get("ARCHYOS_EXPECTED_PACKAGES", "70"))
    print("catalog", len(entries), "apps",
          "OK" if len(entries) == expected_apps and not missing else "FAIL",
          "expected", expected_apps, "missing", missing)
    if len(entries) != expected_apps or missing:
        failures.append("catalog validation failed")

    backend_sources = {
        path.name: path.read_text(encoding="utf-8")
        for path in (ROOT / "backend").glob("*.py")
    }
    forbidden = []
    for name, text in backend_sources.items():
        if "shell=True" in text or "os.system(" in text:
            if name == "shell.py" and "INTENCIONAL" in text:
                continue  # the user-facing Terminal is allowed to run shell input
            forbidden.append(f"{name}: shell execution")
        if "archyos123" in text:
            forbidden.append(f"{name}: fixed hotspot password")
    print("backend hardening", "OK" if not forbidden else "FAIL", forbidden)
    if forbidden:
        failures.extend(forbidden)

    required_props = (
        "cloudError", "wifiScanning", "homeColumns", "storeUpdateAvailable",
        "uiUpdateState", "uiUpdateAvailable",
    )
    bridge = backend_sources.get("bridge.py", "")
    missing_props = [prop for prop in required_props if prop not in bridge]
    print("bridge props", "OK" if not missing_props else "FAIL", missing_props)
    if missing_props:
        failures.append("missing bridge properties: " + ", ".join(missing_props))

    bash = shutil.which("bash")
    if not bash:
        for candidate in (
            r"C:\Program Files\Git\bin\bash.exe",
            r"C:\Program Files\Git\usr\bin\bash.exe",
            r"C:\msys64\usr\bin\bash.exe",
        ):
            if pathlib.Path(candidate).is_file():
                bash = candidate
                break
    if bash:
        for shell_script in (
            ROOT / "build_archyos.sh",
            ROOT / "inject_ui.sh",
            ROOT / "scripts" / "build-ui-update.sh",
            ROOT / "packaging" / "deploy-ui-update.sh",
            ROOT / "packaging" / "archyos-ui-update",
        ):
            result = run([bash, "-n", str(shell_script)])
            print(shell_script.name, "OK" if result.returncode == 0 else "FAIL")
            if result.returncode:
                failures.append(f"{shell_script.name}: {result.stderr.strip()}")
    else:
        print("bash -n skipped (bash not found)")

    required_files = [
        "backend/securefs.py",
        "backend/uiupdater.py",
        "packaging/release-config.json",
        "packaging/archyos-ui-update",
        "scripts/build-ui-update.sh",
        "store/updates/ui/ui-update.json",
        ".github/workflows/ci.yml",
    ]
    missing_files = [item for item in required_files if not (ROOT / item).exists()]
    print("required files", "OK" if not missing_files else "FAIL", missing_files)
    if missing_files:
        failures.append("missing files: " + ", ".join(missing_files))

    if failures:
        print("\nINTEGRATION_FAIL")
        for item in failures:
            print("-", item)
        return 1
    print("\nINTEGRATION_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
