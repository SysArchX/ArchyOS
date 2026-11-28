#!/usr/bin/env python3
"""Verify that store/build_packages.py is deterministic.

The catalog, its checksum and every package must be byte-identical after two
consecutive rebuilds. Run from anywhere: python tools/check_determinism.py
"""

from __future__ import annotations

import hashlib
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
TARGETS = [ROOT / "store" / "catalog.json", ROOT / "store" / "catalog.json.sha256"]
TARGETS.extend(sorted((ROOT / "store" / "packages").glob("*.tar.gz")))


def snapshot() -> dict[str, str]:
    return {
        str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in TARGETS
    }


def main() -> int:
    env = dict(os.environ, SOURCE_DATE_EPOCH="1700000000")
    # Normalize first: files may have been generated with another epoch.
    subprocess.run(
        [sys.executable, "-m", "store.build_packages"],
        cwd=ROOT,
        env=env,
        text=True,
        capture_output=True,
        check=True,
    )
    before = snapshot()
    for _ in range(2):
        result = subprocess.run(
            [sys.executable, "-m", "store.build_packages"],
            cwd=ROOT,
            env=env,
            text=True,
            capture_output=True,
        )
        if result.returncode:
            print(result.stdout, result.stderr)
            return result.returncode
    after = snapshot()
    changed = sorted(key for key in before if before.get(key) != after.get(key))
    added = sorted(set(after) - set(before))
    removed = sorted(set(before) - set(after))
    if changed or added or removed:
        print("DETERMINISM_FAIL")
        print("changed:", changed)
        print("added:", added)
        print("removed:", removed)
        return 1
    print(f"DETERMINISM_OK ({len(after)} arquivos, 2 rebuilds sem mudanças)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
