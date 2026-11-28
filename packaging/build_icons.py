"""Build the ArchyOS icon set as rounded-square app tiles.

Sources:
  * icons/vector/*.svg -> vendored Papirus Linux icon theme artwork (GPL-3.0),
    downloaded from papirus-icon-theme and committed so the build stays
    offline and deterministic.  LICENSE-PAPIRUS.txt ships alongside.

Format:
  * 108x108 RGBA PNG (2x the 54 px home-screen tile).
  * Rounded-square tile, 20 px corner radius at 108 px.  This is the "square
    with soft corners" format used by modern app launchers; it replaces the
    old superellipse/squircle, whose steep corners cut the Papirus artwork.
  * The full SVG is drawn *contained* inside the tile (86% of the canvas), so
    no part of the original icon is clipped.  The rounded mask is applied
    last: anything outside the tile becomes transparent.

The result is a real Linux app icon, complete and uncut, with no gradient
plate and no white glyph painted on top.
"""

import pathlib
import sys

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QGuiApplication, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer

BASE = pathlib.Path(__file__).resolve().parent.parent
ICONS = BASE / "icons"
VECTORS = ICONS / "vector"
OUT = ICONS / "generated"

SIZE = 108
CORNER_RADIUS = 20      # px at 108 -> 10 px at the 54 px tile
ART_SCALE = 0.86        # keep the whole SVG inside the rounded square
MASK_OVERSAMPLE = 4     # smooth antialiased mask edges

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


def rounded_mask() -> QImage:
    """White rounded square on transparent, rendered large then smoothed."""
    big = SIZE * MASK_OVERSAMPLE
    image = QImage(big, big, QImage.Format_ARGB32_Premultiplied)
    image.fill(Qt.transparent)
    painter = QPainter(image)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setPen(Qt.NoPen)
    painter.setBrush(QColor("#FFFFFF"))
    radius = CORNER_RADIUS * MASK_OVERSAMPLE
    painter.drawRoundedRect(QRectF(0, 0, big, big), radius, radius)
    painter.end()
    return image.scaled(SIZE, SIZE, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)


def save(image: QImage, name: str) -> pathlib.Path:
    OUT.mkdir(parents=True, exist_ok=True)
    target = OUT / (name + ".png")
    image.save(str(target), "PNG")
    return target


def build(app_id: str, glyph: str, mask: QImage, report: list) -> None:
    source = VECTORS / (glyph + ".svg")
    if not source.exists():
        raise SystemExit("SVG ausente: %s" % source)

    renderer = QSvgRenderer(source.read_bytes())
    if not renderer.isValid():
        raise SystemExit("SVG invalido: %s" % source)

    out = canvas()
    painter = QPainter(out)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setRenderHint(QPainter.SmoothPixmapTransform, True)

    # Contained drawing: the artwork keeps its proportions and its own
    # padding.  No zoom, so nothing is cropped.
    box = SIZE * ART_SCALE
    offset = (SIZE - box) / 2
    renderer.render(
        painter,
        QRectF(QPointF(offset, offset), QPointF(box, box)),
    )

    # Mask last: only the rounded-square tile survives.
    painter.setCompositionMode(QPainter.CompositionMode_DestinationIn)
    painter.drawImage(QRectF(0, 0, SIZE, SIZE), mask)
    painter.end()

    report.append(
        "rounded-square %-9s <- %s -> %s"
        % (app_id, source.name, save(out, app_id).name)
    )


def main() -> int:
    app = QGuiApplication.instance() or QGuiApplication(sys.argv[:1])
    mask = rounded_mask()
    report = []
    for app_id, glyph in ICONS_TO_BUILD.items():
        build(app_id, glyph, mask, report)
    for line in report:
        print(line)
    del app
    return 0


if __name__ == "__main__":
    sys.exit(main())
