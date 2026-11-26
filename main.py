import os
import pathlib
import sys

BASE = pathlib.Path(__file__).resolve().parent
if str(BASE) not in sys.path:
    sys.path.insert(0, str(BASE))

from PySide6.QtCore import QTimer, QUrl  # noqa: E402
from PySide6.QtGui import QFont, QGuiApplication  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickWindow  # noqa: E402,F401

from backend.bridge import Bridge  # noqa: E402
from backend.config import Config  # noqa: E402
from backend.theme import Theme  # noqa: E402

APP_NAME = "ArchyOS"


def main():
    args = sys.argv[1:]
    selftest = "--selftest" in args
    shot_path = None
    if "--shot" in args:
        index = args.index("--shot")
        if index + 1 < len(args):
            shot_path = args[index + 1]

    if selftest or shot_path:
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

    # Keep the UI on the GPU; on the Pi 3B+ the VideoCore IV handles the scene graph.
    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    os.environ.setdefault("QT_ENABLE_HIGHDPI_SCALING", "0")

    app = QGuiApplication(sys.argv)
    app.setApplicationName(APP_NAME)
    app.setApplicationDisplayName(APP_NAME)
    app.setApplicationVersion("1.0")
    app.setOrganizationName("SysArchX")

    # SF Pro is not shipped with Arch; the fallback chain keeps the iOS-like
    # geometry on the Pi (Noto Sans) and on Windows (Segoe UI).
    families = (
        ["Segoe UI", "Inter", "Arial"]
        if os.name == "nt"
        else ["SF Pro Text", "Inter", "Noto Sans", "Roboto", "DejaVu Sans"]
    )
    font = QFont()
    font.setFamilies(families)
    font.setPointSize(9)
    app.setFont(font)

    config = Config()
    bridge = Bridge(config)
    theme = Theme(config)
    app.aboutToQuit.connect(bridge.shutdown)

    engine = QQmlApplicationEngine()
    engine.warnings.connect(
        lambda warnings: [print(f"[QML] {w.toString()}", file=sys.stderr) for w in warnings]
    )
    engine.rootContext().setContextProperty("sys", bridge)
    engine.rootContext().setContextProperty("theme", theme)

    qml_file = BASE / "Main.qml"
    engine.load(QUrl.fromLocalFile(str(qml_file)))

    if not engine.rootObjects():
        print("[ArchyOS] Falha ao carregar a interface QML.", file=sys.stderr)
        return 1

    window = engine.rootObjects()[0]

    if selftest or shot_path:

        def grab_image():
            if hasattr(window, "grabWindow"):
                return window.grabWindow()
            import shiboken6

            quick = shiboken6.wrapInstance(
                shiboken6.getCppPointer(window)[0], QQuickWindow
            )
            return quick.grabWindow()

        def capture():
            ok = True
            if shot_path:
                try:
                    image = grab_image()
                    target = pathlib.Path(shot_path)
                    if not target.is_absolute():
                        target = BASE / target
                    target.parent.mkdir(parents=True, exist_ok=True)
                    ok = image.save(str(target))
                    print(f"[ArchyOS] screenshot: {target} ({ok})", flush=True)
                except Exception as exc:  # pragma: no cover - diagnostic only
                    ok = False
                    print(f"[ArchyOS] screenshot falhou: {exc}", file=sys.stderr, flush=True)
            if selftest:
                print(
                    f"[ArchyOS] QML carregado com sucesso em 320x480 (shot={ok}).",
                    flush=True,
                )
                QTimer.singleShot(50, app.quit)

        QTimer.singleShot(2000, capture)
        QTimer.singleShot(8000, app.quit)

    exit_code = app.exec()
    # Tear the QML tree down before the Python context objects die, otherwise
    # remaining bindings evaluate against null and raise TypeErrors on exit.
    engine.clearComponentCache()
    del engine
    return exit_code


if __name__ == "__main__":
    sys.exit(main())
