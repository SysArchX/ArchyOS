"""Touchscreen calibration with an affine 3x3 transform.

Four to nine taps are collected through ``sys.addCalibrationPoint(x, y)``.  The
screen coordinates of every tap are computed from the current display geometry,
so the UI only has to forward the raw touch position.  Once enough points exist,
a least-squares affine transform is fitted, validated and persisted in
``data/calibration.json``.  On Linux the transform is applied with ``xinput``
(or written as a tslib ``pointercal`` file when explicitly configured); on
Windows the change is simulated and kept in the JSON file.
"""

from __future__ import annotations

import math
import os
import pathlib
import shutil
import subprocess

from .config import APP_DIR, DATA_DIR
from .securefs import atomic_write_bytes, atomic_write_json, read_json

PATH = DATA_DIR / "calibration.json"
MIN_POINTS = 4
MAX_POINTS = 9


def _clamp(value, low, high, default):
    try:
        return max(low, min(high, float(value)))
    except (TypeError, ValueError):
        return default


def _solve(matrix, vector):
    """Solve a small linear system with partial pivoting; None if singular."""
    size = len(vector)
    rows = [list(matrix[index]) + [float(vector[index])] for index in range(size)]
    for column in range(size):
        pivot = max(range(column, size), key=lambda row: abs(rows[row][column]))
        if abs(rows[pivot][column]) < 1e-12:
            return None
        rows[column], rows[pivot] = rows[pivot], rows[column]
        divisor = rows[column][column]
        rows[column] = [value / divisor for value in rows[column]]
        for row in range(size):
            if row == column:
                continue
            factor = rows[row][column]
            if factor:
                rows[row] = [
                    value - factor * top for value, top in zip(rows[row], rows[column])
                ]
    return [row[-1] for row in rows]


def grid_targets(count, width, height):
    """Expected screen positions for a 4, 5 or 9 point calibration."""
    if count == 5:
        positions = [(0.08, 0.08), (0.92, 0.08), (0.5, 0.5),
                     (0.08, 0.92), (0.92, 0.92)]
    elif count >= 9:
        positions = [(x, y) for y in (0.08, 0.5, 0.92) for x in (0.08, 0.5, 0.92)]
    else:
        positions = [(0.08, 0.08), (0.92, 0.08), (0.08, 0.92), (0.92, 0.92)]
    return [(round(x * width, 1), round(y * height, 1)) for x, y in positions[:count]]


class CalibrationService:
    """Collect taps, fit the transform and apply it to the active touch device."""

    def __init__(self, path=PATH, config=None):
        self.path = pathlib.Path(path)
        self.cfg = config
        self.points = []
        self.matrix = []
        self.applied = False
        self.message = ""
        self.width = 800
        self.height = 480
        self._load()

    def _load(self):
        raw, ok = read_json(self.path, None)
        if not ok or not isinstance(raw, dict):
            return
        self.width = int(_clamp(raw.get("width", self.width), 320, 4096, 800))
        self.height = int(_clamp(raw.get("height", self.height), 240, 4096, 480))
        for item in raw.get("points", [])[:MAX_POINTS]:
            if not isinstance(item, dict):
                continue
            x = _clamp(item.get("x"), -4096, 4096, None)
            y = _clamp(item.get("y"), -4096, 4096, None)
            tx = _clamp(item.get("tx"), 0, 4096, None)
            ty = _clamp(item.get("ty"), 0, 4096, None)
            if None not in (x, y, tx, ty):
                self.points.append({"x": x, "y": y, "tx": tx, "ty": ty})
        matrix = raw.get("matrix")
        if isinstance(matrix, list) and len(matrix) == 9:
            values = [_clamp(value, -1e6, 1e6, None) for value in matrix]
            if None not in values:
                self.matrix = values
        self.applied = bool(raw.get("applied", False))

    def _save(self):
        payload = {
            "version": 1,
            "width": self.width,
            "height": self.height,
            "points": self.points,
            "matrix": self.matrix,
            "applied": self.applied,
        }
        atomic_write_json(self.path, payload, 0o600)

    def targets(self, count=None):
        total = max(MIN_POINTS, min(MAX_POINTS, int(count or len(self.points) or MIN_POINTS)))
        return grid_targets(total, self.width, self.height)

    def status(self):
        return {
            "points": list(self.points),
            "targets": self.targets(),
            "count": len(self.points),
            "required": MIN_POINTS,
            "matrix": list(self.matrix),
            "applied": self.applied,
            "message": self.message,
            "width": self.width,
            "height": self.height,
        }

    def add_point(self, x, y):
        if len(self.points) >= MAX_POINTS:
            self.message = "Limite de 9 pontos atingido"
            return False
        raw_x = _clamp(x, -4096, 4096, None)
        raw_y = _clamp(y, -4096, 4096, None)
        if raw_x is None or raw_y is None or not math.isfinite(raw_x) or not math.isfinite(raw_y):
            self.message = "Coordenada invalida"
            return False
        targets = self.targets(len(self.points) + 1)
        tx, ty = targets[len(self.points)]
        self.points.append({"x": raw_x, "y": raw_y, "tx": tx, "ty": ty})
        self.matrix = []
        self.applied = False
        self.message = f"Ponto {len(self.points)} de {MAX_POINTS} coletado"
        self._save()
        return True

    def reset(self):
        self.points = []
        self.matrix = []
        self.applied = False
        self.message = "Calibração reiniciada"
        self._save()
        return True

    def fit(self):
        """Return the 9 coefficients of the homogeneous affine matrix."""
        if len(self.points) < MIN_POINTS:
            self.message = f"São necessários pelo menos {MIN_POINTS} pontos"
            return None
        # Normal equations for [a, b, c] and [d, e, f].
        sums = [[0.0] * 4 for _ in range(3)]
        for point in self.points:
            x, y = point["x"], point["y"]
            basis = (x, y, 1.0)
            for row in range(3):
                for column in range(3):
                    sums[row][column] += basis[row] * basis[column]
        coefficients = []
        for target_key in ("tx", "ty"):
            rhs = [0.0] * 3
            for index, point in enumerate(self.points):
                basis = (point["x"], point["y"], 1.0)
                for row in range(3):
                    rhs[row] += basis[row] * point[target_key]
            solved = _solve(sums, rhs)
            if solved is None:
                self.message = "Pontos degenerados · toque em locais distintos"
                return None
            coefficients.extend(solved)
        matrix = coefficients + [0.0, 0.0, 1.0]
        max_error = 0.0
        for point in self.points:
            x, y = point["x"], point["y"]
            predicted_x = matrix[0] * x + matrix[1] * y + matrix[2]
            predicted_y = matrix[3] * x + matrix[4] * y + matrix[5]
            max_error = max(
                max_error,
                math.hypot(predicted_x - point["tx"], predicted_y - point["ty"]),
            )
        limit = max(24.0, min(self.width, self.height) * 0.12)
        if max_error > limit:
            self.message = f"Erro de calibração alto ({max_error:.0f}px) · repita os toques"
            return None
        return [round(value, 8) for value in matrix]

    def _xinput_device(self):
        try:
            listing = subprocess.run(
                ["xinput", "list", "--name-only"],
                capture_output=True, text=True, timeout=6, check=False,
            )
        except Exception:
            return None
        for line in (listing.stdout or "").splitlines():
            name = line.strip()
            if name and any(word in name.lower() for word in ("touch", "tslib", "flexfb")):
                return name
        return None

    def _apply_xinput(self, matrix):
        name = self._xinput_device()
        if not name:
            return False
        try:
            lookup = subprocess.run(
                ["xinput", "list", "--id-only", name],
                capture_output=True, text=True, timeout=6, check=False,
            )
            device_id = lookup.stdout.strip().splitlines()[0].strip()
            if not device_id.isdigit():
                return False
            # X11 expects a normalized 3x3 transform.  The fitted matrix is in
            # pixel units, so divide the linear terms by the touch range.
            a, b, c, d, e, f = matrix[:6]
            values = [
                a / self.width, b / self.height, c / self.width,
                d / self.width, e / self.height, f / self.height,
                0, 0, 1,
            ]
            text = " ".join(f"{value:.8f}" for value in values)
            result = subprocess.run(
                ["xinput", "set-prop", device_id,
                 "Coordinate Transformation Matrix", *text.split()],
                capture_output=True, text=True, timeout=8, check=False,
            )
            return result.returncode == 0
        except (OSError, IndexError, ValueError):
            return False

    def _apply_pointercal(self, matrix):
        override = os.environ.get("ARCHYOS_POINTERCAL", "")
        candidates = []
        if override:
            candidates.append(pathlib.Path(override))
        if os.name != "nt":
            candidates.append(pathlib.Path("/etc/pointercal"))
        target = next((item for item in candidates if item.parent.is_dir()), None)
        if target is None:
            return False
        a, b, c, d, e, f = matrix[:6]
        line = f"{a:.3f} {b:.3f} {c:.3f} {d:.3f} {e:.3f} {f:.3f} 65536\n"
        try:
            atomic_write_bytes(target, line.encode("ascii"), 0o644)
            return True
        except OSError:
            return False

    def apply(self):
        matrix = self.fit()
        if matrix is None:
            return False
        self.matrix = matrix
        applied = False
        detail = "matriz salva"
        if os.name == "nt" or not shutil.which("xinput"):
            detail = "simulado (sem xinput)"
            applied = True
        elif self._apply_xinput(matrix):
            detail = "xinput atualizado"
            applied = True
        elif self._apply_pointercal(matrix):
            detail = "tslib pointercal atualizado"
            applied = True
        else:
            detail = "dispositivo de toque indisponível"
        self.applied = applied
        self.message = f"Calibração aplicada · {detail}"
        self._save()
        return applied
