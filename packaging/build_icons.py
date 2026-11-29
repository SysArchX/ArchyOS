"""Build the ArchyOS icon set: silkscreened line art, no tile.

The icon is the mark itself.  There is no plate, no rounded square and no cut
corner behind it: the glyph is printed straight onto whatever the surface is,
the way a control panel is silkscreened.  Everything else is one system:

  * one grid: 32 units square, glyph drawn inside the safe area;
  * one stroke: 2.1 units, round caps and joins, bone (#F2EEE3);
  * one colour rule: the line art is bone, exactly one detail is the accent;
  * one optical size: every glyph is cropped to its own bounds and fitted into
    84% of the canvas, so no icon looks bigger than its neighbour.

The accent is baked per direction, so the marks follow the active palette:
icons/generated/{cobre,fosforo,cobalto}/<app>.png.  The copper build is also
copied to icons/generated/<app>.png for UI slots that predate appIconFor().

Output: 108 px RGBA PNG with a transparent field, rendered at 4x and reduced,
so the 46 px home mark stays crisp on the Pi.
"""

import pathlib
import sys

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QGuiApplication,
    QImage,
    QPainter,
    QPainterPath,
    QPen,
)

BASE = pathlib.Path(__file__).resolve().parent.parent
ICONS = BASE / "icons"
OUT = ICONS / "generated"

SIZE = 108
SS = 4                  # supersample factor, reduced at the end
GRID = 32.0             # drawing grid; every glyph coordinate is in these units
STROKE = 2.1
BOX = 0.84              # glyph fits 84% of the canvas, centred

BONE = QColor("#F2EEE3")
MUTED = QColor(242, 238, 227, 165)
ENGRAVE = QColor(0, 0, 0, 90)
DIRECTIONS = (
    ("cobre", QColor("#D2743A")),
    ("fosforo", QColor("#9DBE5C")),
    ("cobalto", QColor("#6D9BD8")),
)


# ---------------------------------------------------------------- primitives
def ink(painter: QPainter, color=BONE, width=STROKE) -> None:
    pen = QPen(color)
    pen.setWidthF(width)
    pen.setCapStyle(Qt.RoundCap)
    pen.setJoinStyle(Qt.RoundJoin)
    painter.setPen(pen)
    painter.setBrush(Qt.NoBrush)


def solid(painter: QPainter, color) -> None:
    painter.setPen(Qt.NoPen)
    painter.setBrush(color)


def line(painter: QPainter, x1, y1, x2, y2) -> None:
    painter.drawLine(QPointF(x1, y1), QPointF(x2, y2))


def polyline(painter: QPainter, points, close=False) -> None:
    path = QPainterPath()
    path.moveTo(QPointF(*points[0]))
    for point in points[1:]:
        path.lineTo(QPointF(*point))
    if close:
        path.closeSubpath()
    painter.drawPath(path)


def arc(painter: QPainter, cx, cy, radius, start_deg, sweep_deg) -> None:
    """Open arc; angles are Qt's counterclockwise degrees."""
    path = QPainterPath()
    rect = QRectF(cx - radius, cy - radius, radius * 2, radius * 2)
    path.arcMoveTo(rect, start_deg)
    path.arcTo(rect, start_deg, sweep_deg)
    painter.drawPath(path)


# -------------------------------------------------------------------- glyphs
def g_terminal(p, accent):
    """A shell window: bar, prompt chevron and a cursor that is the accent."""
    ink(p)
    p.drawRoundedRect(QRectF(5.4, 8.0, 21.2, 16.0), 2.0, 2.0)
    line(p, 6.6, 11.5, 25.4, 11.5)
    polyline(p, [(9.4, 14.5), (12.0, 17.2), (9.4, 19.9)])
    ink(p, accent, 2.4)
    line(p, 14.3, 19.9, 18.6, 19.9)


def g_settings(p, accent):
    """Three control rails with their knobs; the middle knob is the accent."""
    rails = ((11.4, 10.8), (16.0, 20.4), (20.6, 14.6))
    ink(p, MUTED, 1.8)
    for y, _ in rails:
        line(p, 6.6, y, 25.4, y)
    for y, knob_x in rails:
        solid(p, accent if y == 16.0 else BONE)
        p.drawEllipse(QPointF(knob_x, y), 2.5, 2.5)


def g_files(p, accent):
    """A folder with its tab, and one accent rule on the label line."""
    ink(p)
    path = QPainterPath()
    path.moveTo(5.4, 22.3)
    path.lineTo(5.4, 9.7)
    path.quadTo(5.4, 8.7, 6.5, 8.7)
    path.lineTo(11.4, 8.7)
    path.lineTo(13.5, 11.4)
    path.lineTo(25.3, 11.4)
    path.quadTo(26.6, 11.4, 26.6, 12.6)
    path.lineTo(26.6, 22.3)
    path.quadTo(26.6, 23.5, 25.3, 23.5)
    path.lineTo(6.7, 23.5)
    path.quadTo(5.4, 23.5, 5.4, 22.3)
    path.closeSubpath()
    p.drawPath(path)
    line(p, 9.6, 17.6, 17.4, 17.6)
    ink(p, accent, 2.4)
    line(p, 9.6, 20.6, 15.2, 20.6)


def g_notes(p, accent):
    """A sheet with a folded corner and one accent rule."""
    ink(p)
    polyline(
        p,
        [(7.6, 5.9), (19.7, 5.9), (25.3, 11.5), (25.3, 26.1), (7.6, 26.1)],
        close=True,
    )
    polyline(p, [(19.7, 5.9), (19.7, 11.5), (25.3, 11.5)])
    ink(p, MUTED, 1.9)
    line(p, 11.2, 15.4, 21.6, 15.4)
    line(p, 11.2, 18.8, 19.4, 18.8)
    ink(p, accent, 2.3)
    line(p, 11.2, 22.4, 16.6, 22.4)


def g_monitor(p, accent):
    """A display on a stand; the trace inside is the accent."""
    ink(p)
    p.drawRoundedRect(QRectF(5.0, 6.8, 22.0, 13.9), 1.8, 1.8)
    line(p, 16.0, 20.7, 16.0, 23.4)
    line(p, 11.4, 23.4, 20.6, 23.4)
    ink(p, accent, 2.3)
    polyline(p, [(8.5, 17.1), (12.0, 13.0), (15.3, 15.3), (18.9, 10.4), (23.3, 12.9)])


def g_wifi(p, accent):
    """Three waves and the accent node they come from."""
    ink(p)
    for radius in (4.8, 8.8, 12.8):
        arc(p, 16.0, 23.6, radius, 45, 90)
    solid(p, accent)
    p.drawEllipse(QPointF(16.0, 23.6), 1.9, 1.9)


def g_energy(p, accent):
    """Battery with its terminal; the bolt inside is the accent."""
    ink(p)
    p.drawRoundedRect(QRectF(5.4, 9.7, 19.6, 13.1), 2.0, 2.0)
    solid(p, BONE)
    p.drawRoundedRect(QRectF(26.0, 14.1, 1.6, 4.3), 0.7, 0.7)
    solid(p, accent)
    polyline(
        p,
        [
            (17.6, 11.6),
            (12.0, 18.2),
            (15.4, 18.2),
            (14.3, 21.2),
            (20.1, 14.5),
            (16.6, 14.5),
        ],
        close=True,
    )


def g_store(p, accent):
    """A parcel bag; the handle carries the accent."""
    ink(p)
    polyline(p, [(7.5, 11.6), (24.5, 11.6), (23.5, 26.0), (8.5, 26.0)], close=True)
    ink(p, accent, 2.2)
    arc(p, 16.0, 11.6, 4.6, 0, 180)
    ink(p, BONE, 1.9)
    line(p, 12.4, 16.2, 12.4, 21.4)
    line(p, 19.6, 16.2, 19.6, 21.4)


def g_grid(p, accent):
    """A matrix of cells; the last one is filled with the accent."""
    ink(p)
    for x, y in ((6.0, 6.0), (17.2, 6.0), (6.0, 17.2)):
        p.drawRoundedRect(QRectF(x, y, 8.8, 8.8), 1.7, 1.7)
    solid(p, accent)
    p.drawRoundedRect(QRectF(17.2, 17.2, 8.8, 8.8), 1.7, 1.7)


def g_image(p, accent):
    """A frame with a horizon; the sun inside is the accent."""
    ink(p)
    p.drawRoundedRect(QRectF(5.2, 6.6, 21.6, 18.8), 2.0, 2.0)
    polyline(p, [(8.0, 22.4), (13.4, 16.4), (17.2, 20.0), (20.0, 17.4), (24.0, 21.6)])
    solid(p, accent)
    p.drawEllipse(QPointF(11.6, 12.8), 2.1, 2.1)


def g_signal(p, accent):
    """Four bars rising; the tallest one carries the accent."""
    bars = ((8.2, 4.4), (13.2, 8.2), (18.2, 12.0), (23.2, 15.8))
    for x, height in bars[:-1]:
        ink(p, BONE, 2.6)
        line(p, x, 21.8, x, 21.8 - height)
    ink(p, accent, 2.6)
    line(p, bars[-1][0], 21.8, bars[-1][0], 21.8 - bars[-1][1])


def g_lock(p, accent):
    """Body and shackle; the keyhole is the accent."""
    ink(p)
    p.drawRoundedRect(QRectF(7.6, 14.0, 16.8, 12.2), 2.0, 2.0)
    arc(p, 16.0, 14.0, 5.2, 0, 180)
    solid(p, accent)
    p.drawEllipse(QPointF(16.0, 20.0), 1.8, 1.8)


def g_search(p, accent):
    """Lens and handle; the handle is the accent."""
    ink(p)
    p.drawEllipse(QPointF(14.0, 13.6), 6.6, 6.6)
    ink(p, accent, 2.6)
    line(p, 18.8, 18.4, 24.4, 24.0)


def g_key(p, accent):
    """Bow, shaft and teeth; the last tooth is the accent."""
    ink(p)
    p.drawEllipse(QPointF(10.4, 12.6), 3.8, 3.8)
    line(p, 14.2, 12.6, 25.4, 12.6)
    line(p, 21.0, 12.6, 21.0, 16.4)
    ink(p, accent, 2.4)
    line(p, 25.4, 12.6, 25.4, 15.4)


def g_clock(p, accent):
    """Dial with two hands; the long hand is the accent."""
    ink(p)
    p.drawEllipse(QPointF(16.0, 16.0), 10.2, 10.2)
    line(p, 16.0, 16.0, 16.0, 9.8)
    ink(p, accent, 2.6)
    line(p, 16.0, 16.0, 20.6, 18.4)


def g_power(p, accent):
    """The open circle and its stem, the stem in the accent."""
    ink(p)
    arc(p, 16.0, 16.8, 7.8, 120, 300)
    ink(p, accent, 2.6)
    line(p, 16.0, 6.6, 16.0, 16.2)


GLYPHS = {
    "terminal": g_terminal,
    "settings": g_settings,
    "files": g_files,
    "notes": g_notes,
    "monitor": g_monitor,
    "wifi": g_wifi,
    "energy": g_energy,
    "store": g_store,
    "grid": g_grid,
    "image": g_image,
    "signal": g_signal,
    "lock": g_lock,
    "search": g_search,
    "key": g_key,
    "clock": g_clock,
    "power": g_power,
}


# --------------------------------------------------------------------- build
def canvas(size: int) -> QImage:
    image = QImage(size, size, QImage.Format_ARGB32_Premultiplied)
    image.fill(Qt.transparent)
    return image


def glyph_layer(glyph_fn, accent: QColor) -> QImage:
    """Glyph on its own transparent layer, engraved then inked, on the grid."""
    layer = canvas(SIZE * SS)
    painter = QPainter(layer)
    painter.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
    painter.scale(SIZE * SS / GRID, SIZE * SS / GRID)

    # 1. Engraved shadow, half the stroke offset down-right.
    painter.save()
    painter.translate(0.28, 0.34)
    glyph_fn(painter, ENGRAVE)
    painter.restore()

    # 2. The line art itself.
    glyph_fn(painter, accent)
    painter.end()
    return layer


def glyph_bounds(image: QImage):
    """Tight alpha bounding box in pixels."""
    width = image.width()
    left, top, right, bottom = width, width, -1, -1
    for y in range(width):
        for x in range(width):
            if image.pixelColor(x, y).alpha() > 8:
                if x < left:
                    left = x
                if y < top:
                    top = y
                if x > right:
                    right = x
                if y > bottom:
                    bottom = y
    if right < 0:
        return None
    return (left, top, right, bottom)


def compose(glyph_fn, accent: QColor) -> QImage:
    """Tight-crop the glyph and fit it into the canvas at its optical size."""
    layer = glyph_layer(glyph_fn, accent)
    bounds = glyph_bounds(layer)
    if bounds is None:
        raise SystemExit("glifo vazio")

    left, top, right, bottom = bounds
    width = right - left + 1
    height = bottom - top + 1

    image = canvas(SIZE * SS)
    painter = QPainter(image)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setRenderHint(QPainter.SmoothPixmapTransform, True)

    scale = BOX * image.width() / max(width, height)
    target_w = width * scale
    target_h = height * scale
    painter.drawImage(
        QRectF(
            (image.width() - target_w) / 2,
            (image.height() - target_h) / 2,
            target_w,
            target_h,
        ),
        layer,
        QRectF(left, top, width, height),
    )
    painter.end()

    return image.scaled(SIZE, SIZE, Qt.KeepAspectRatio, Qt.SmoothTransformation)


def main() -> int:
    app = QGuiApplication.instance() or QGuiApplication(sys.argv[:1])
    report = []

    # Guard: every glyph has to be drawn on the grid, not on the canvas edge.
    for app_id, glyph_fn in GLYPHS.items():
        layer = glyph_layer(glyph_fn, BONE)
        bounds = glyph_bounds(layer)
        limit = SIZE * SS
        if bounds is None or bounds[0] < 1 or bounds[1] < 1 or bounds[2] > limit - 1 or bounds[3] > limit - 1:
            raise SystemExit("glifo fora do grid: %s -> %s" % (app_id, bounds))

    for direction, accent in DIRECTIONS:
        folder = OUT / direction
        folder.mkdir(parents=True, exist_ok=True)
        for app_id, glyph_fn in GLYPHS.items():
            image = compose(glyph_fn, accent)
            if not image.save(str(folder / (app_id + ".png")), "PNG"):
                raise SystemExit("falha ao salvar %s/%s" % (direction, app_id))
        report.append("%-8s %s -> %s" % (direction, str(len(GLYPHS)).rjust(2) + " icones", folder))

    for app_id, glyph_fn in GLYPHS.items():
        image = compose(glyph_fn, DIRECTIONS[0][1])
        if not image.save(str(OUT / (app_id + ".png")), "PNG"):
            raise SystemExit("falha ao salvar %s" % app_id)

    for entry in report:
        print(entry)
    print("raiz     copia cobre para slots antigos -> %s" % OUT)
    del app
    return 0


if __name__ == "__main__":
    sys.exit(main())
