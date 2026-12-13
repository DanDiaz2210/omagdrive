#include <QCoreApplication>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QStringList>
#include <QTextStream>

#include "DriveManager.h"
#include "ThemeManager.h"

int main(int argc, char *argv[]) {
  bool wantHelp = false;
  bool wantUninstall = false;
  bool forceFlag = false;
  bool wantSync = false;
  QString syncId;
  QString syncMode = QStringLiteral("bisync");
  bool notifySuccess = false;
  bool wantSchedule = false;
  QString scheduleId;
  QString scheduleSpec;

  for (int i = 1; i < argc; ++i) {
    const QString arg = QString::fromLocal8Bit(argv[i]);
    if (arg == QStringLiteral("--help") || arg == QStringLiteral("-h")) wantHelp = true;
    else if (arg == QStringLiteral("--uninstall")) wantUninstall = true;
    else if (arg == QStringLiteral("--force")) forceFlag = true;
    else if (arg == QStringLiteral("--dry-run")) syncMode = QStringLiteral("dry-run");
    else if (arg == QStringLiteral("--resync")) syncMode = QStringLiteral("resync");
    else if (arg == QStringLiteral("--notify")) notifySuccess = true;
    else if (arg == QStringLiteral("--sync") && i + 1 < argc) {
      wantSync = true;
      syncId = QString::fromLocal8Bit(argv[++i]);
    } else if (arg == QStringLiteral("--schedule") && i + 2 < argc) {
      wantSchedule = true;
      scheduleId = QString::fromLocal8Bit(argv[++i]);
      scheduleSpec = QString::fromLocal8Bit(argv[++i]);
    }
  }

  if (wantHelp) {
    QTextStream out(stdout);
    out << "OmaGDrive - Gestor nativo de Google Drive (rclone) para Omarchy\n\n"
        << "Uso:\n"
        << "  omagdrive                              Abre la aplicación gráfica\n"
        << "  omagdrive --sync <id>                  Ejecuta bisync seguro y actualiza el estado\n"
        << "  omagdrive --schedule <id> <min|manual> Cambia la frecuencia automática (5-1440 min o manual)\n"
        << "  omagdrive --uninstall                  Sincroniza cambios pendientes y desinstala OmaGDrive\n"
        << "  omagdrive --uninstall --force          Desinstala incluso si alguna sincronización falla\n"
        << "  omagdrive --help                       Muestra esta ayuda\n";
    return 0;
  }

  if (wantSchedule) {
    QCoreApplication cliApp(argc, argv);
    cliApp.setApplicationName(QStringLiteral("OmaGDrive"));
    DriveManager drive;
    return drive.runCliSchedule(scheduleId, scheduleSpec);
  }

  if (wantSync) {
    QCoreApplication cliApp(argc, argv);
    cliApp.setApplicationName(QStringLiteral("OmaGDrive"));
    DriveManager drive;
    return drive.runCliSync(syncId, syncMode, notifySuccess);
  }

  if (wantUninstall) {
    QCoreApplication cliApp(argc, argv);
    cliApp.setApplicationName(QStringLiteral("OmaGDrive"));
    DriveManager drive;
    return drive.runCliUninstall(forceFlag);
  }

  QQuickStyle::setStyle(QStringLiteral("Basic"));

  QGuiApplication app(argc, argv);
  app.setApplicationName(QStringLiteral("OmaGDrive"));
  app.setApplicationDisplayName(QStringLiteral("OmaGDrive"));
  app.setDesktopFileName(QStringLiteral("omagdrive"));
  app.setOrganizationName(QStringLiteral("DanDiaz2210"));

  ThemeManager theme;
  DriveManager drive;
  drive.ensureBarPluginInstalled();

  QQmlApplicationEngine engine;
  engine.rootContext()->setContextProperty(QStringLiteral("Theme"), &theme);
  engine.rootContext()->setContextProperty(QStringLiteral("Drive"), &drive);

  QObject::connect(
    &engine,
    &QQmlApplicationEngine::objectCreationFailed,
    &app,
    []() { QCoreApplication::exit(-1); },
    Qt::QueuedConnection
  );

  engine.loadFromModule("OmaGDrive", "Main");
  return app.exec();
}
