"""Build the ArchyOS icon set with the exact Squircle mask.

Sources:
  * icons/squircle-mask.png  -> 180x180 alpha mask cropped from the user's
    reference: the white margin is discarded, only the black squircle shape is
    used.  It is applied at 108x108 (2x the 54 px home-screen tile).
  * icons/vector/*.svg       -> vendored Phosphor Icons "fill" glyphs (MIT),
    downloaded from phosphor-icons/core and committed so the build stays
    offline and deterministic.  LICENSE-PHOSPHOR.txt ships alongside them.

Every generated icon is a solid gradient squircle with a white glyph and fully
transparent corners.  No legacy artwork or white background survives.
"""

import pathlib
import sys

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QGuiApplication,
    QImage,
    QLinearGradient,
    QPainter,
)
from PySide6.QtSvg import QSvgRenderer

BASE = pathlib.Path(__file__).resolve().parent.parent
ICONS = BASE / "icons"
VECTORS = ICONS / "vector"
MASK = ICONS / "squircle-mask.png"
OUT = ICONS / "generated"

SIZE = 108

# (svg name, gradient top, gradient bottom)
ICONS_TO_BUILD = {
    "terminal": ("terminal", "#6E8391", "#3E7373"),
    "settings": ("settings", "#8A789C", "#5F566B"),
    "files": ("files", "#C98241", "#A9652F"),
    "notes": ("notes", "#8FBF87", "#5F8A5A"),
    "monitor": ("monitor", "#A9652F", "#6E8391"),
    "wifi": ("wifi", "#7FB3B3", "#3E7373"),
    "energy": ("energy", "#C98241", "#D97757"),
    "store": ("store", "#A9652F", "#6E8391"),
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


def build(app_id: str, glyph: str, top: str, bottom: str, report: list) -> None:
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

    out = canvas()
    painter = QPainter(out)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setRenderHint(QPainter.SmoothPixmapTransform, True)

    gradient = QLinearGradient(0, 0, SIZE, SIZE)
    gradient.setColorAt(0.0, QColor(top))
    gradient.setColorAt(1.0, QColor(bottom))
    painter.fillRect(QRectF(0, 0, SIZE, SIZE), gradient)

    sheen = QLinearGradient(0, 0, 0, SIZE * 0.7)
    sheen.setColorAt(0.0, QColor(255, 255, 255, 36))
    sheen.setColorAt(1.0, QColor(255, 255, 255, 0))
    painter.fillRect(QRectF(0, 0, SIZE, SIZE), sheen)

    data = source.read_text(encoding="utf-8").replace("currentColor", "#FFFFFF")
    renderer = QSvgRenderer(data.encode("utf-8"))
    if not renderer.isValid():
        raise SystemExit("SVG invalido: %s" % source)
    box = SIZE * 0.54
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
    for app_id, (glyph, top, bottom) in ICONS_TO_BUILD.items():
        build(app_id, glyph, top, bottom, report)
    for line in report:
        print(line)
    del app
    return 0


if __name__ == "__main__":
    sys.exit(main())
