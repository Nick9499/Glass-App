#include <QApplication>
#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QPainterPath>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QRegion>
#include <QStandardPaths>
#include <QTcpSocket>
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
    const bool isMock = parser.isSet(mockOpt) || isShot;
    const bool isWayland = QGuiApplication::platformName().startsWith(QStringLiteral("wayland"));

#ifdef Q_OS_WIN
    auto portOpen = [](quint16 port) {
        QTcpSocket s;
        s.connectToHost(QStringLiteral("127.0.0.1"), port);
        return s.waitForConnected(150);
    };
    auto startHidden = [](const QString &exe, const QStringList &args, const QString &wd) {
        STARTUPINFOW si{};
        si.cb = sizeof(si);
        si.dwFlags = STARTF_USESHOWWINDOW;
        si.wShowWindow = SW_HIDE;
        PROCESS_INFORMATION pi{};
        QString cmd = QLatin1Char('"') + QDir::toNativeSeparators(exe) + QLatin1Char('"');
        for (const QString &a : args) {
            if (a.contains(QLatin1Char(' '))) cmd += QLatin1String(" \"") + a + QLatin1Char('"');
            else cmd += QLatin1Char(' ') + a;
        }
        std::wstring cmdW = cmd.toStdWString();
        std::wstring wdW = QDir::toNativeSeparators(wd).toStdWString();
        if (CreateProcessW(nullptr, cmdW.data(), nullptr, nullptr, FALSE,
                           CREATE_NO_WINDOW | DETACHED_PROCESS, nullptr,
                           wd.isEmpty() ? nullptr : wdW.c_str(), &si, &pi)) {
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
        }
    };
    if (!isMock) {
        const QString appDir = QCoreApplication::applicationDirPath();
        const QString localData = qEnvironmentVariable("LOCALAPPDATA");
        if (!localData.isEmpty() && !portOpen(8912)) {
            const QString soloistExe = QDir(localData).filePath(QStringLiteral("glassmusic/soloist.exe"));
            if (QFileInfo::exists(soloistExe)) {
                startHidden(soloistExe, {
                    QStringLiteral("-n"), QStringLiteral("Glass Music (Lossless)"),
                    QStringLiteral("--integrator-name"), QStringLiteral("glassmusic"),
                    QStringLiteral("--ws"), QStringLiteral("127.0.0.1:8912"),
                    QStringLiteral("--cache-size"), QStringLiteral("1024"),
                }, QFileInfo(soloistExe).absolutePath());
            }
        }
        if (!portOpen(43822)) {
            const QString daemonExe = QDir(appDir).filePath(QStringLiteral("glassmusicd.exe"));
            if (QFileInfo::exists(daemonExe)) {
                startHidden(daemonExe, {}, appDir);
            }
        }
    }
#endif

    MusicBackend backend(isMock, parser.value(viewOpt), parser.isSet(miniOpt));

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
