#include <QApplication>
#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QPainterPath>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QRegion>
#include <QTimer>

#ifdef HAVE_KF6_WS
#include <KWindowEffects>
#endif

#ifdef Q_OS_WIN
#include <windows.h>
#include <dwmapi.h>
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#endif

#include "backend.h"

int main(int argc, char *argv[]) {
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("glassmusic"));
    app.setDesktopFileName(QStringLiteral("glassmusic"));

    QCommandLineParser parser;
    parser.addHelpOption();
    QCommandLineOption mockOpt(QStringLiteral("mock"), QStringLiteral("Use mock Spotify data for preview."));
    QCommandLineOption viewOpt(QStringLiteral("view"), QStringLiteral("Initial view."), QStringLiteral("name"), QStringLiteral("now"));
    QCommandLineOption miniOpt(QStringLiteral("mini"), QStringLiteral("Start in mini player mode."));
    QCommandLineOption shotOpt(QStringLiteral("screenshot"), QStringLiteral("Save PNG."), QStringLiteral("path"));
    parser.addOption(mockOpt);
    parser.addOption(viewOpt);
    parser.addOption(miniOpt);
    parser.addOption(shotOpt);
    parser.process(app);

    const bool isShot = parser.isSet(shotOpt);
    const bool isWayland = QGuiApplication::platformName().startsWith(QStringLiteral("wayland"));
    MusicBackend backend(parser.isSet(mockOpt) || isShot, parser.value(viewOpt), parser.isSet(miniOpt));

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("music"), &backend);
    engine.loadFromModule("GlassMusic", "Main");
    if (engine.rootObjects().isEmpty()) return 1;
    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!win) return 1;

    auto updateBlur = [win, isWayland]() {
#ifdef HAVE_KF6_WS
        if (isWayland) {
            QPainterPath p;
            p.addRoundedRect(QRectF(0, 0, win->width(), win->height()), 20.0, 20.0);
            KWindowEffects::enableBlurBehind(win, true, QRegion(p.toFillPolygon().toPolygon()));
        }
#else
        Q_UNUSED(isWayland);
#endif
#ifdef Q_OS_WIN
        HWND hwnd = reinterpret_cast<HWND>(win->winId());
        if (hwnd) {
            BOOL dark = TRUE;
            DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, sizeof(dark));
            int corner = 2; // DWMWCP_ROUND
            DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));
            int backdrop = 3; // DWMSBT_TRANSIENTWINDOW (Acrylic)
            DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
        }
#else
        Q_UNUSED(win);
#endif
    };
    QObject::connect(win, &QWindow::widthChanged, win, updateBlur);
    QObject::connect(win, &QWindow::heightChanged, win, updateBlur);
    if (!isShot) updateBlur();

    win->show();
    if (isShot) {
        QTimer::singleShot(450, win, [win, path = parser.value(shotOpt)]() {
            QCoreApplication::exit(win->grabWindow().save(path) ? 0 : 2);
        });
    }
    return app.exec();
}
