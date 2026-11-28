"""Build the ArchyOS icon set with the exact Squircle mask.

Sources:
  * icons/squircle-mask.png  -> 180x180 alpha mask cropped from the user's
    reference: the white margin is discarded, only the black squircle shape is
    used.  It is applied at 108x108 (2x the 54 px home-screen tile).
  * icons/vector/*.svg       -> vendored Papirus Linux icon theme artwork
    (GPL-3.0), downloaded from papirus-icon-theme and committed so the build
    stays offline and deterministic.  LICENSE-PAPIRUS.txt ships alongside.

The Papirus artwork is drawn in full colour at its original proportions and
clipped by the same squircle mask.  There is no separate gradient plate and no
white glyph painted on top: the result reads as a real Linux app icon.
"""

import pathlib
import sys

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QGuiApplication, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer

BASE = pathlib.Path(__file__).resolve().parent.parent
ICONS = BASE / "icons"
VECTORS = ICONS / "vector"
MASK = ICONS / "squircle-mask.png"
OUT = ICONS / "generated"

SIZE = 108

# app id -> Papirus SVG name vendored in icons/vector/
ICONS_TO_BUILD = {
    "terminal": "terminal",
    "settings": "settings",
    "files": "files",
    "notes": "notes",
    "monitor": "monitor",
    "wifi": "wifi",
    "energy": "energy",
    "store": "store",
}


def canvas() -> QImage:
    image = QImage(SIZE, SIZE, QImage.Format_ARGB32_Premultiplied)
    image.fill(Qt.transparent)
    return image


def save(image: QImage, name: str) -> pathlib.Path:
    OUT.mkdir(parents=True, exist_ok=True)
    target = OUT / (name + ".png")
    image.save(str(target), "PNG")
    return target


def build(app_id: str, glyph: str, report: list) -> None:
    source = VECTORS / (glyph + ".svg")
    if not source.exists():
        raise SystemExit("SVG ausente: %s" % source)
    if not MASK.exists():
        raise SystemExit("Mascara ausente: %s" % MASK)

    mask = QImage(str(MASK)).scaled(
        SIZE, SIZE, Qt.IgnoreAspectRatio, Qt.SmoothTransformation
    )
    if mask.isNull():
        raise SystemExit("Mascara invalida: %s" % MASK)

    renderer = QSvgRenderer(source.read_bytes())
    if not renderer.isValid():
        raise SystemExit("SVG invalido: %s" % source)

    out = canvas()
    painter = QPainter(out)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setRenderHint(QPainter.SmoothPixmapTransform, True)

    # Slight overscan so the artwork reaches the squircle edge; Papirus icons
    # already contain their own padding and shadows.
    box = SIZE * 1.06
    renderer.render(
        painter,
        QRectF(QPointF((SIZE - box) / 2, (SIZE - box) / 2), QPointF(box, box)),
    )

    # The mask is the last operation: nothing outside the squircle survives.
    painter.setCompositionMode(QPainter.CompositionMode_DestinationIn)
    painter.drawImage(QRectF(0, 0, SIZE, SIZE), mask)
    painter.end()

    report.append("squircle %-9s <- %s -> %s" % (app_id, source.name, save(out, app_id).name))


def main() -> int:
    app = QGuiApplication.instance() or QGuiApplication(sys.argv[:1])
    report = []
    for app_id, glyph in ICONS_TO_BUILD.items():
        build(app_id, glyph, report)
    for line in report:
        print(line)
    del app
    return 0


if __name__ == "__main__":
    sys.exit(main())
