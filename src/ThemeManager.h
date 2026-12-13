#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QObject>
#include <QString>

class ThemeManager : public QObject {
  Q_OBJECT

  Q_PROPERTY(bool darkMode READ darkMode NOTIFY themeChanged)
  Q_PROPERTY(QColor background READ background NOTIFY themeChanged)
  Q_PROPERTY(QColor surface READ surface NOTIFY themeChanged)
  Q_PROPERTY(QColor surfaceDeep READ surfaceDeep NOTIFY themeChanged)
  Q_PROPERTY(QColor surfaceHover READ surfaceHover NOTIFY themeChanged)
  Q_PROPERTY(QColor border READ border NOTIFY themeChanged)
  Q_PROPERTY(QColor foreground READ foreground NOTIFY themeChanged)
  Q_PROPERTY(QColor muted READ muted NOTIFY themeChanged)
  Q_PROPERTY(QColor accent READ accent NOTIFY themeChanged)
  Q_PROPERTY(QColor green READ green NOTIFY themeChanged)
  Q_PROPERTY(QColor yellow READ yellow NOTIFY themeChanged)
  Q_PROPERTY(QColor orange READ orange NOTIFY themeChanged)
  Q_PROPERTY(QColor red READ red NOTIFY themeChanged)
  Q_PROPERTY(QString fontFamily READ fontFamily NOTIFY themeChanged)
  Q_PROPERTY(QString monoFamily READ monoFamily NOTIFY themeChanged)

public:
  explicit ThemeManager(QObject *parent = nullptr);

  bool darkMode() const { return m_darkMode; }
  QColor background() const { return m_background; }
  QColor surface() const { return m_surface; }
  QColor surfaceDeep() const { return m_surfaceDeep; }
  QColor surfaceHover() const { return m_surfaceHover; }
  QColor border() const { return m_border; }
  QColor foreground() const { return m_foreground; }
  QColor muted() const { return m_muted; }
  QColor accent() const { return m_accent; }
  QColor green() const { return m_green; }
  QColor yellow() const { return m_yellow; }
  QColor orange() const { return m_orange; }
  QColor red() const { return m_red; }
  QString fontFamily() const { return m_fontFamily; }
  QString monoFamily() const { return m_monoFamily; }

  Q_INVOKABLE void reload();

signals:
  void themeChanged();

private:
  void watchPaths();
  QString colorsTomlPath() const;

  QFileSystemWatcher m_watcher;
  bool m_darkMode = true;
  QColor m_background{"#1e222a"};
  QColor m_surface{"#282c34"};
  QColor m_surfaceDeep{"#181a1f"};
  QColor m_surfaceHover{"#323742"};
  QColor m_border{"#3e4451"};
  QColor m_foreground{"#abb2bf"};
  QColor m_muted{"#7a8290"};
  QColor m_accent{"#61afef"};
  QColor m_green{"#98c379"};
  QColor m_yellow{"#e5c07b"};
  QColor m_orange{"#d19a66"};
  QColor m_red{"#e06c75"};
  QString m_fontFamily{"sans-serif"};
  QString m_monoFamily{"monospace"};
};
