"""Build the ArchyOS icon set.

Sources:
  * icons/*.png|jpg  -> the user supplied Archy OS icons (terminal, ajustes, arquivos, notas)
  * Lucide SVG       -> clean vector glyphs for Monitor, Wi-Fi and Energia

Every icon is normalised to a 108x108 (2x) square tile with a small corner cut
so the whole home screen shares the same Archy OS geometry.  The generated files
live in icons/generated/ and are what the QML layer loads.
"""

import pathlib
import sys
import urllib.request

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QGuiApplication,
    QImage,
    QLinearGradient,
    QPainter,
    QPainterPath,
)

BASE = pathlib.Path(__file__).resolve().parent.parent
ICONS = BASE / "icons"
OUT = ICONS / "generated"

SIZE = 108
RADIUS = SIZE * 5.0 / 54.0   # 54 px tile with radius 5 -> 108 px with radius 10
LUCIDE = "https://raw.githubusercontent.com/lucide-icons/lucide/main/icons/{}.svg"

LOCAL = {
    "terminal": "term.png",
    "settings": "ajusteeeess.png",
    "files": "arquivos ios.png",
    "notes": "notesios.jpg",
}

GLYPHS = {
    "monitor": ("activity", "#A9652F", "#6E8391"),
    "wifi": ("wifi", "#7FB3B3", "#3E7373"),
    "energy": ("zap", "#C98241", "#D97757"),
    "store": ("store", "#A9652F", "#6E8391"),
}

# Used when GitHub is unreachable so the build never breaks.
FALLBACK = {
    "activity": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M22 12h-4l-3 9L9 3l-3 9H2"/></svg>',
    "wifi": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 13a11 11 0 0 1 14 0"/><path d="M8.5 16.5a6 6 0 0 1 7 0"/><path d="M2 9a16 16 0 0 1 20 0"/><line x1="12" y1="20" x2="12.01" y2="20"/></svg>',
    "zap": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M13 2 3 14h8l-1 8 10-12h-8l1-8z"/></svg>',
    "store": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8h16l-1 12H5L4 8Z"/><path d="M9 8V6a3 3 0 0 1 6 0v2"/><path d="M4 8 3 4h18l-1 4"/></svg>',
}


def tile_path(rect: QRectF) -> QPainterPath:
    path = QPainterPath()
    path.addRoundedRect(rect, RADIUS, RADIUS)
    return path


def canvas() -> QImage:
    image = QImage(SIZE, SIZE, QImage.Format_ARGB32_Premultiplied)
    image.fill(Qt.transparent)
    return image


def save(image: QImage, name: str) -> pathlib.Path:
    OUT.mkdir(parents=True, exist_ok=True)
    target = OUT / (name + ".png")
    image.save(str(target), "PNG")
    return target


def cover_crop(image: QImage) -> QImage:
    image = image.convertToFormat(QImage.Format_ARGB32_Premultiplied)
    w, h = image.width(), image.height()
    side = min(w, h)
    cropped = image.copy((w - side) // 2, (h - side) // 2, side, side)
    return cropped.scaled(SIZE, SIZE, Qt.KeepAspectRatio, Qt.SmoothTransformation)


def build_local(app_id: str, filename: str, report: list) -> None:
    source = ICONS / filename
    if not source.exists():
        report.append(f"FALTANDO {source}")
        return
    image = cover_crop(QImage(str(source)))
    out = canvas()
    painter = QPainter(out)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setRenderHint(QPainter.SmoothPixmapTransform, True)
    painter.setClipPath(tile_path(QRectF(0, 0, SIZE, SIZE)))
    painter.drawImage(QRectF(0, 0, SIZE, SIZE), image)
    painter.end()
    report.append(f"local  {app_id:<9} <- {filename} -> {save(out, app_id).name}")


def svg_text(name: str) -> str:
    try:
        with urllib.request.urlopen(LUCIDE.format(name), timeout=12) as response:
            text = response.read().decode("utf-8")
        if "<svg" in text:
            return text.replace("currentColor", "#FFFFFF")
    except Exception:
        pass
    return FALLBACK[name].replace("currentColor", "#FFFFFF")


def build_glyph(app_id: str, glyph: str, top: str, bottom: str, report: list) -> None:
    from PySide6.QtSvg import QSvgRenderer

    out = canvas()
    painter = QPainter(out)
    painter.setRenderHint(QPainter.Antialiasing, True)
    painter.setClipPath(tile_path(QRectF(0, 0, SIZE, SIZE)))

    gradient = QLinearGradient(0, 0, SIZE, SIZE)
    gradient.setColorAt(0.0, QColor(top))
    gradient.setColorAt(1.0, QColor(bottom))
    painter.fillPath(tile_path(QRectF(0, 0, SIZE, SIZE)), gradient)

    # Soft radial sheen from the top, the way Archy OS icons catch light.
    sheen = QLinearGradient(0, 0, 0, SIZE * 0.6)
    sheen.setColorAt(0.0, QColor(255, 255, 255, 40))
    sheen.setColorAt(1.0, QColor(255, 255, 255, 0))
    painter.fillPath(tile_path(QRectF(0, 0, SIZE, SIZE)), sheen)

    data = svg_text(glyph).encode("utf-8")
    renderer = QSvgRenderer(data)
    if not renderer.isValid():
        report.append(f"SVG invalido para {app_id}, usando fallback")
        renderer = QSvgRenderer(FALLBACK[glyph].replace("currentColor", "#FFFFFF").encode("utf-8"))
    box = SIZE * 0.50
    renderer.render(painter, QRectF(QPointF((SIZE - box) / 2, (SIZE - box) / 2), QPointF(box, box)))

    painter.end()
    report.append(f"vetor  {app_id:<9} <- {glyph} -> {save(out, app_id).name}")


def main() -> int:
    app = QGuiApplication.instance() or QGuiApplication(sys.argv[:1])
    report = []
    for app_id, filename in LOCAL.items():
        build_local(app_id, filename, report)
    for app_id, (glyph, top, bottom) in GLYPHS.items():
        build_glyph(app_id, glyph, top, bottom, report)
    for line in report:
        print(line)
    print(f"\n{OUT} -> {len(list(OUT.glob('*.png')))} icones")
    del app
    return 0


if __name__ == "__main__":
    sys.exit(main())
