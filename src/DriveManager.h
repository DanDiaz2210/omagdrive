#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QNetworkAccessManager>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class DriveManager : public QObject {
  Q_OBJECT

  Q_PROPERTY(QString rootDir READ rootDir CONSTANT)
  Q_PROPERTY(bool hasRclone READ hasRclone NOTIFY environmentChanged)
  Q_PROPERTY(bool hasFuse3 READ hasFuse3 NOTIFY environmentChanged)
  Q_PROPERTY(QString rcloneVersion READ rcloneVersion NOTIFY environmentChanged)
  Q_PROPERTY(QStringList existingRemotes READ existingRemotes NOTIFY environmentChanged)
  Q_PROPERTY(bool hasSavedCustomApi READ hasSavedCustomApi NOTIFY environmentChanged)
  Q_PROPERTY(QVariantList accounts READ accounts NOTIFY accountsChanged)
  Q_PROPERTY(int accountCount READ accountCount NOTIFY accountsChanged)
  Q_PROPERTY(QString selectedAccountId READ selectedAccountId WRITE setSelectedAccountId NOTIFY selectedAccountIdChanged)
  Q_PROPERTY(bool oauthRunning READ oauthRunning NOTIFY oauthChanged)
  Q_PROPERTY(QString oauthStatus READ oauthStatus NOTIFY oauthChanged)
  Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY statusBannerChanged)

public:
  explicit DriveManager(QObject *parent = nullptr);
  ~DriveManager() override;

  QString rootDir() const { return m_rootDir; }
  bool hasRclone() const { return m_hasRclone; }
  bool hasFuse3() const { return m_hasFuse3; }
  QString rcloneVersion() const { return m_rcloneVersion; }
  QStringList existingRemotes() const { return m_existingRemotes; }
  bool hasSavedCustomApi() const;
  QVariantList accounts() const;
  int accountCount() const { return m_accounts.size(); }
  QString selectedAccountId() const { return m_selectedAccountId; }
  void setSelectedAccountId(const QString &id);
  bool oauthRunning() const { return m_oauthProc != nullptr; }
  QString oauthStatus() const { return m_oauthStatus; }
  QString statusBanner() const { return m_statusBanner; }

  Q_INVOKABLE void refreshEnvironment();
  Q_INVOKABLE void installDependencies();

  Q_INVOKABLE void startOAuthConnect(
    const QString &remoteName,
    const QString &clientId = QString(),
    const QString &clientSecret = QString()
  );
  Q_INVOKABLE void startUpdateRemoteApi(
    const QString &accountId,
    const QString &clientId,
    const QString &clientSecret
  );
  Q_INVOKABLE QVariantMap getRemoteApiCredentials(const QString &remoteWithColon) const;
  Q_INVOKABLE QVariantMap firstSavedCustomApi() const;
  Q_INVOKABLE void cancelOAuth();
  Q_INVOKABLE void lookupRemoteEmail(const QString &remoteName);

  Q_INVOKABLE QString suggestedLocalPath(const QString &accountName) const;
  Q_INVOKABLE QString resolveAccountPath(const QString &baseLocation, const QString &accountName) const;
  Q_INVOKABLE QString urlToLocalPath(const QString &urlStr) const;
  Q_INVOKABLE QString addAccount(
    const QString &name,
    const QString &remote,
    const QString &mode,
    int intervalMinutes,
    bool autoEnabled,
    const QString &customLocalPath = QString(),
    bool runInitialAction = true,
    const QString &knownEmail = QString()
  );
  Q_INVOKABLE void removeAccount(const QString &id, bool deleteLocalFiles = false);

  // Safe rename & external rename recovery
  Q_INVOKABLE QString renameAccount(const QString &id, const QString &newName, bool closeOpenProcesses = true);
  Q_INVOKABLE QString adoptRenamedFolder(const QString &id);
  Q_INVOKABLE void scanFolderIntegrity();

  // Safe mode transitions with open-file detection, VFS flush, and final sync
  Q_INVOKABLE QStringList openProcessesForAccount(const QString &id) const;
  Q_INVOKABLE void switchAccountModeSafe(const QString &id, const QString &targetMode, bool closeOpenProcesses = true);
  Q_INVOKABLE void updateAccountMode(const QString &id, const QString &mode);
  Q_INVOKABLE void updateAccountSchedule(const QString &id, bool autoEnabled, int intervalMinutes);
  Q_INVOKABLE void updateAccountExcludes(const QString &id, const QString &excludesText);

  Q_INVOKABLE void syncAccount(const QString &id, const QString &mode = QStringLiteral("bisync"));
  Q_INVOKABLE void mountAccount(const QString &id);
  Q_INVOKABLE void unmountAccount(const QString &id);
  Q_INVOKABLE void refreshQuota(const QString &id);
  Q_INVOKABLE void refreshAccountEmail(const QString &id);
  Q_INVOKABLE void refreshMountStates();

  Q_INVOKABLE void openAccountFolder(const QString &id);
  Q_INVOKABLE void openRootFolder();
  Q_INVOKABLE QVariantMap getAccount(const QString &id) const;
  Q_INVOKABLE QString formatBytes(double bytes) const;
  Q_INVOKABLE QString formatRelativeTime(double timestampMs) const;

  // Safe CLI helpers (used by systemd timers & terminal)
  void ensureBarPluginInstalled() const;
  int runCliSync(const QString &id, const QString &mode = QStringLiteral("bisync"), bool notifyOnSuccess = false);
  int runCliSchedule(const QString &id, const QString &spec);
  int runCliUninstall(bool force = false);

signals:
  void environmentChanged();
  void accountsChanged();
  void selectedAccountIdChanged();
  void oauthChanged();
  void oauthFinished(bool ok, const QString &remoteName, const QString &message);
  void remoteEmailResolved(const QString &remoteName, const QString &email);
  void statusBannerChanged();

private:
  struct Account {
    QString id;
    QString name;
    QString email;
    QString remote;
    QString localPath;
    QString mode = QStringLiteral("bisync"); // "bisync" | "mount"
    int intervalMinutes = 5;
    bool autoEnabled = true;
    QStringList excludes = {
        QStringLiteral(".git/**"),
        QStringLiteral("node_modules/**"),
        QStringLiteral("*.tmp"),
        QStringLiteral("**/.obsidian/workspace.json"),
        QStringLiteral("**/.obsidian/workspace-mobile.json")
    };
    QString lastStatus = QStringLiteral("idle"); // "idle" | "ok" | "error"
    qint64 lastSyncMs = 0;
    QString lastSummary = QStringLiteral("Listo");
    double quotaUsed = -1;
    double quotaTotal = -1;
    bool busy = false;
    QString busyMode;
    int progressPercent = -1;
    QString progressTransferred;
    QString progressSpeed;
    QString progressEta;
    QString progressFile;
    bool mounted = false;
    bool hasCustomApi = false;
    bool folderMissing = false;
    QString detectedRenamedPath;
    QString detectedRenamedName;
    QStringList logLines;
  };

  struct RemoteApiInfo {
    QString clientId;
    QString clientSecret;
    bool isCustom() const { return !clientId.trimmed().isEmpty(); }
  };

  struct OpenProcInfo {
    qint64 pid = 0;
    QString name;
  };

  static constexpr const char *kMarkerFileName = ".omagdrive-id";

  QString configPath() const;
  QString systemdUserDir() const;
  QString slugify(const QString &input) const;
  QString sanitizeFolderName(const QString &input) const;
  QString sanitizeRemote(const QString &remote) const;
  QString nextAvailableRemoteName() const;
  QString normalizeRemoteWithColon(const QString &remote) const;
  int findAccountIndex(const QString &id) const;

  void loadConfig();
  void saveConfig() const;
  void appendAccountLog(Account &acc, const QString &line);
  void parseRcloneProgressLine(Account &acc, const QString &line);
  void resetAccountProgress(Account &acc);
  void setBanner(const QString &msg);
  void sendNotification(const QString &title, const QString &body, bool critical = false) const;

  void writeFolderMarker(const QString &dirPath, const QString &accountId) const;
  QString readFolderMarker(const QString &dirPath) const;
  bool verifyBisyncFolderPresent(Account &acc);
  QString findRenamedFolderForId(const QString &accountId, const QString &expectedPath) const;
  QString readRemoteAccessToken(const QString &remoteWithColon) const;
  void refreshRemoteApiInfo();
  void applyRemoteApiFlags();
  void fetchDriveUserEmail(const QString &remoteWithColon, const QString &accountId);

  QList<OpenProcInfo> findOpenProcesses(const QString &dirPath) const;
  bool closeProcessesGracefully(const QString &dirPath, QStringList *stillOpenOut = nullptr) const;
  bool flushAndUnmountSync(const Account &acc, int timeoutMs = 20000) const;
  int runBisyncBlocking(const Account &acc, const QString &mode, QString *outputOut = nullptr) const;
  bool clearFolderContentsSafely(const QString &dirPath) const;

  bool isPathMounted(const QString &path) const;
  void ensureFileManagerBookmark() const;
  void removeFileManagerBookmark() const;
  void pollMountCompletion(const QString &id, int attemptsLeft);
  void syncSystemdUnitsFor(const Account &acc);
  void removeSystemdUnitsFor(const QString &id);
  void runSystemctl(const QStringList &args) const;

  QString m_rootDir;
  bool m_hasRclone = false;
  bool m_hasFuse3 = false;
  QString m_rcloneVersion;
  QStringList m_existingRemotes;
  QHash<QString, RemoteApiInfo> m_remoteApiInfo;
  QList<Account> m_accounts;
  QString m_selectedAccountId;
  QString m_statusBanner;

  QNetworkAccessManager m_net;
  QProcess *m_oauthProc = nullptr;
  QString m_oauthRemote;
  QString m_oauthStatus;
  QHash<QString, QProcess *> m_syncProcs;
  QHash<QString, QProcess *> m_quotaProcs;
  QFileSystemWatcher m_configWatcher;
  QTimer m_pollTimer;
};
