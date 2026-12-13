#include "ThemeManager.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>

ThemeManager::ThemeManager(QObject *parent) : QObject(parent) {
  m_monoFamily = QFontDatabase::systemFont(QFontDatabase::FixedFont).family();
  if (m_monoFamily.isEmpty()) m_monoFamily = QStringLiteral("monospace");
  m_fontFamily = QFontDatabase::systemFont(QFontDatabase::GeneralFont).family();
  if (m_fontFamily.isEmpty()) m_fontFamily = m_monoFamily;

  connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this]() {
    QTimer::singleShot(120, this, &ThemeManager::reload);
  });
  connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this]() {
    QTimer::singleShot(150, this, &ThemeManager::reload);
  });

  reload();
}

QString ThemeManager::colorsTomlPath() const {
  const QString home = QDir::homePath();
  const QString statePath = home + QStringLiteral("/.local/state/omarchy/current/theme/colors.toml");
  if (QFileInfo::exists(statePath)) return statePath;
  const QString cfgPath = home + QStringLiteral("/.config/omarchy/current/theme/colors.toml");
  if (QFileInfo::exists(cfgPath)) return cfgPath;
  return statePath;
}

void ThemeManager::watchPaths() {
  const QStringList existing = m_watcher.files() + m_watcher.directories();
  if (!existing.isEmpty()) m_watcher.removePaths(existing);

  const QString home = QDir::homePath();
  const QStringList candidates = {
    home + QStringLiteral("/.local/state/omarchy/current"),
    home + QStringLiteral("/.local/state/omarchy/current/theme"),
    colorsTomlPath()
  };
  for (const QString &path : candidates) {
    if (QFileInfo::exists(path)) m_watcher.addPath(path);
  }
}

void ThemeManager::reload() {
  watchPaths();

  QFile file(colorsTomlPath());
  if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
    emit themeChanged();
    return;
  }

  QHash<QString, QString> kv;
  static const QRegularExpression re(QStringLiteral(R"re(^\s*([a-zA-Z0-9_.-]+)\s*=\s*"([^"]*)"\s*$)re"));
  QTextStream in(&file);
  while (!in.atEnd()) {
    const QString line = in.readLine().trimmed();
    if (line.isEmpty() || line.startsWith('#')) continue;
    const auto m = re.match(line);
    if (m.hasMatch()) kv.insert(m.captured(1), m.captured(2));
  }

  auto pick = [&](const QString &key, const QColor &fallback) -> QColor {
    const QString raw = kv.value(key);
    if (raw.isEmpty()) return fallback;
    const QColor c(raw);
    return c.isValid() ? c : fallback;
  };

  m_darkMode = kv.value(QStringLiteral("mode"), QStringLiteral("dark")).toLower() != QStringLiteral("light");
  m_background = pick(QStringLiteral("background"), m_darkMode ? QColor("#282c34") : QColor("#f5f5f5"));
  m_surfaceDeep = pick(QStringLiteral("darker_background"), m_darkMode ? m_background.darker(118) : m_background.darker(105));
  m_surface = pick(QStringLiteral("dark_background"), m_darkMode ? m_background.darker(108) : m_background.lighter(103));
  m_surfaceHover = pick(QStringLiteral("lighter_background"), m_darkMode ? m_background.lighter(122) : m_background.darker(108));
  m_foreground = pick(QStringLiteral("foreground"), m_darkMode ? QColor("#d0d4dc") : QColor("#22262e"));
  m_accent = pick(QStringLiteral("accent"), QColor("#61afef"));
  m_green = pick(QStringLiteral("green"), QColor("#98c379"));
  m_yellow = pick(QStringLiteral("yellow"), QColor("#e5c07b"));
  m_orange = pick(QStringLiteral("orange"), QColor("#d19a66"));
  m_red = pick(QStringLiteral("red"), QColor("#e06c75"));

  QColor mutedBase = pick(QStringLiteral("muted"), QColor());
  if (mutedBase.isValid()) {
    m_muted = mutedBase;
  } else {
    m_muted = m_foreground;
    m_muted.setAlphaF(0.68);
  }

  m_border = pick(QStringLiteral("selection"), m_surfaceHover);
  m_border.setAlphaF(m_darkMode ? 0.85 : 0.55);

  emit themeChanged();
}
