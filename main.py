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
    # Automation must not be blocked by the first-run wizard.  This flag is
    # process-local: it never writes onboardingComplete to the user's config.
    skip_onboarding = "--skip-onboarding" in args or selftest or "--shot" in args
    if skip_onboarding:
        os.environ["ARCHYOS_SKIP_ONBOARDING"] = "1"
    shot_path = None
    if "--shot" in args:
        index = args.index("--shot")
        if index + 1 < len(args):
            shot_path = args[index + 1]
    shot_size = (320, 480)
    raw_size = os.environ.get("ARCHYOS_SHOT_SIZE", "320x480")
    if "x" in raw_size:
        raw_w, raw_h = raw_size.split("x", 1)
        if raw_w.isdigit() and raw_h.isdigit() and 64 <= int(raw_w) <= 4096 and 64 <= int(raw_h) <= 4096:
            shot_size = (int(raw_w), int(raw_h))
    open_app = ""
    if "--open" in args:
        index = args.index("--open")
        if index + 1 < len(args):
            open_app = args[index + 1]
    # --home unlocks straight to the launcher; used for visual review.
    home_mode = "--home" in args
    open_section = ""
    if "--section" in args:
        index = args.index("--section")
        if index + 1 < len(args):
            open_section = args[index + 1]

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

    # Archy OS usa apenas fontes instaladas localmente; a cadeia mantém a
    # leitura no Pi (Noto Sans) e no Windows (Segoe UI), sem SF Pro.
    families = (
        ["Inter", "Segoe UI", "Arial"]
        if os.name == "nt"
        else ["Inter", "Noto Sans", "Roboto", "DejaVu Sans"]
    )
    font = QFont()
    font.setFamilies(families)
    font.setPointSize(9)
    app.setFont(font)

    config = Config()
    if skip_onboarding:
        # Bridge/QML read onboardingComplete from Config; keep the value in
        # memory only so automation never marks the device as onboarded.
        config.set("onboardingComplete", True, persist=False)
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

    if open_app or home_mode:
        def open_requested():
            window.setProperty("locked", False)
            if not open_app:
                return
            window.launchApp(open_app)
            if open_section and open_app == "settings":
                # Same path the shell uses: the section is applied once the
                # lazily loaded Settings page exists.
                window.openSettingsSection(open_section)
        QTimer.singleShot(300, open_requested)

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
                    window.setProperty("width", shot_size[0])
                    window.setProperty("height", shot_size[1])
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
