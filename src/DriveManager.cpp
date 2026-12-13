#include "DriveManager.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTextStream>
#include <QThread>
#include <QUrl>

#include <csignal>
#include <cstdio>

DriveManager::DriveManager(QObject *parent)
    : QObject(parent),
      m_rootDir(QDir::homePath() + QStringLiteral("/OmaGDrive")) {
  QDir().mkpath(m_rootDir);
  loadConfig();
  if (!m_accounts.isEmpty()) ensureFileManagerBookmark();
  refreshEnvironment();
  refreshMountStates();

  // Ensure existing bisync folders carry their hidden .omagdrive-id marker
  for (auto &acc : m_accounts) {
    if (acc.mode == QStringLiteral("bisync") && QFileInfo::exists(acc.localPath) && !acc.mounted) {
      if (readFolderMarker(acc.localPath).isEmpty()) {
        writeFolderMarker(acc.localPath, acc.id);
        syncSystemdUnitsFor(acc);
      }
    }
  }
  scanFolderIntegrity();

  if (!m_accounts.isEmpty() && m_selectedAccountId.isEmpty()) {
    m_selectedAccountId = m_accounts.first().id;
  }

  for (const auto &acc : m_accounts) {
    refreshQuota(acc.id);
    if (acc.email.isEmpty()) refreshAccountEmail(acc.id);
  }

  connect(&m_pollTimer, &QTimer::timeout, this, [this]() {
    refreshMountStates();
    scanFolderIntegrity();
  });
  m_pollTimer.start(8000);

  // Watch accounts.json so background systemd timer syncs refresh the GUI live
  if (QFileInfo::exists(configPath())) m_configWatcher.addPath(configPath());
  m_configWatcher.addPath(QFileInfo(configPath()).absolutePath());
  auto reloadFromExternal = [this]() {
    QTimer::singleShot(150, this, [this]() {
      if (QFileInfo::exists(configPath()) && !m_configWatcher.files().contains(configPath())) {
        m_configWatcher.addPath(configPath());
      }
      // Preserve live in-memory busy/log states while merging persisted timestamps/status
      QHash<QString, Account> liveState;
      for (const auto &a : m_accounts) liveState.insert(a.id, a);
      loadConfig();
      for (auto &a : m_accounts) {
        if (liveState.contains(a.id)) {
          const Account &prev = liveState[a.id];
          a.busy = prev.busy;
          a.busyMode = prev.busyMode;
          a.progressPercent = prev.progressPercent;
          a.progressTransferred = prev.progressTransferred;
          a.progressSpeed = prev.progressSpeed;
          a.progressEta = prev.progressEta;
          a.progressFile = prev.progressFile;
          a.logLines = prev.logLines;
        }
      }
      refreshMountStates();
      applyRemoteApiFlags();
      emit accountsChanged();
    });
  };
  connect(&m_configWatcher, &QFileSystemWatcher::fileChanged, this, reloadFromExternal);
  connect(&m_configWatcher, &QFileSystemWatcher::directoryChanged, this, reloadFromExternal);
}

DriveManager::~DriveManager() {
  cancelOAuth();
  for (QProcess *proc : m_syncProcs) {
    if (proc) {
      proc->kill();
      proc->waitForFinished(1000);
    }
  }
  for (QProcess *proc : m_quotaProcs) {
    if (proc) {
      proc->kill();
      proc->waitForFinished(500);
    }
  }
}

QString DriveManager::configPath() const {
  return QDir::homePath() + QStringLiteral("/.config/omagdrive/accounts.json");
}

QString DriveManager::systemdUserDir() const {
  return QDir::homePath() + QStringLiteral("/.config/systemd/user");
}

QString DriveManager::slugify(const QString &input) const {
  QString s = input.toLower().trimmed();
  static const QRegularExpression nonAlnum(QStringLiteral("[^a-z0-9]+"));
  s.replace(nonAlnum, QStringLiteral("-"));
  while (s.startsWith('-')) s.remove(0, 1);
  while (s.endsWith('-')) s.chop(1);
  if (s.isEmpty()) s = QStringLiteral("cuenta");
  return s;
}

QString DriveManager::sanitizeFolderName(const QString &input) const {
  QString clean = input.trimmed();
  static const QRegularExpression forbidden(QStringLiteral("[/\\\\:\\*\\?\"<>\\|]+"));
  clean.replace(forbidden, QStringLiteral("-"));
  while (clean.startsWith('.')) clean.remove(0, 1);
  clean = clean.trimmed();
  return clean;
}

QString DriveManager::sanitizeRemote(const QString &remote) const {
  QString r = remote.trimmed();
  while (r.endsWith(':')) r.chop(1);
  static const QRegularExpression invalidChars(QStringLiteral("[^a-zA-Z0-9._-]"));
  r.replace(invalidChars, QStringLiteral("-"));
  if (r.isEmpty()) r = QStringLiteral("gdrive");
  return r;
}

QString DriveManager::nextAvailableRemoteName() const {
  QSet<QString> used;
  for (const QString &r : m_existingRemotes) used.insert(sanitizeRemote(r).toLower());
  for (const auto &acc : m_accounts) used.insert(sanitizeRemote(acc.remote).toLower());

  if (!used.contains(QStringLiteral("gdrive"))) return QStringLiteral("gdrive");
  int idx = 2;
  while (used.contains(QStringLiteral("gdrive-%1").arg(idx))) {
    ++idx;
  }
  return QStringLiteral("gdrive-%1").arg(idx);
}

QString DriveManager::normalizeRemoteWithColon(const QString &remote) const {
  return sanitizeRemote(remote) + QStringLiteral(":");
}

int DriveManager::findAccountIndex(const QString &id) const {
  for (int i = 0; i < m_accounts.size(); ++i) {
    if (m_accounts[i].id == id) return i;
  }
  return -1;
}

QVariantList DriveManager::accounts() const {
  QVariantList list;
  list.reserve(m_accounts.size());
  for (const auto &acc : m_accounts) {
    QVariantMap m;
    m.insert(QStringLiteral("id"), acc.id);
    m.insert(QStringLiteral("name"), acc.name);
    m.insert(QStringLiteral("email"), acc.email);
    m.insert(QStringLiteral("remote"), acc.remote);
    m.insert(QStringLiteral("localPath"), acc.localPath);
    m.insert(QStringLiteral("mode"), acc.mode);
    m.insert(QStringLiteral("intervalMinutes"), acc.intervalMinutes);
    m.insert(QStringLiteral("autoEnabled"), acc.autoEnabled);
    m.insert(QStringLiteral("excludes"), acc.excludes);
    m.insert(QStringLiteral("excludesText"), acc.excludes.join(QStringLiteral("\n")));
    m.insert(QStringLiteral("lastStatus"), acc.lastStatus);
    m.insert(QStringLiteral("lastSyncMs"), static_cast<double>(acc.lastSyncMs));
    m.insert(QStringLiteral("lastSummary"), acc.lastSummary);
    m.insert(QStringLiteral("quotaUsed"), acc.quotaUsed);
    m.insert(QStringLiteral("quotaTotal"), acc.quotaTotal);
    m.insert(QStringLiteral("busy"), acc.busy);
    m.insert(QStringLiteral("busyMode"), acc.busyMode);
    m.insert(QStringLiteral("progressPercent"), acc.progressPercent);
    m.insert(QStringLiteral("progressTransferred"), acc.progressTransferred);
    m.insert(QStringLiteral("progressSpeed"), acc.progressSpeed);
    m.insert(QStringLiteral("progressEta"), acc.progressEta);
    m.insert(QStringLiteral("progressFile"), acc.progressFile);
    m.insert(QStringLiteral("mounted"), acc.mounted);
    m.insert(QStringLiteral("hasCustomApi"), acc.hasCustomApi);
    m.insert(QStringLiteral("folderMissing"), acc.folderMissing);
    m.insert(QStringLiteral("detectedRenamedPath"), acc.detectedRenamedPath);
    m.insert(QStringLiteral("detectedRenamedName"), acc.detectedRenamedName);
    m.insert(QStringLiteral("logLines"), acc.logLines);
    list.append(m);
  }
  return list;
}

QVariantMap DriveManager::getAccount(const QString &id) const {
  const int idx = findAccountIndex(id);
  if (idx < 0) return {};
  return accounts().at(idx).toMap();
}

void DriveManager::setSelectedAccountId(const QString &id) {
  if (m_selectedAccountId == id) return;
  m_selectedAccountId = id;
  emit selectedAccountIdChanged();
}

void DriveManager::setBanner(const QString &msg) {
  if (m_statusBanner == msg) return;
  m_statusBanner = msg;
  emit statusBannerChanged();
}

void DriveManager::sendNotification(const QString &title, const QString &body, bool critical) const {
  const QString bin = QStandardPaths::findExecutable(QStringLiteral("notify-send"));
  if (bin.isEmpty()) return;
  QProcess::startDetached(bin, {
    QStringLiteral("-a"), QStringLiteral("OmaGDrive"),
    QStringLiteral("-u"), critical ? QStringLiteral("critical") : QStringLiteral("normal"),
    title, body
  });
}

void DriveManager::writeFolderMarker(const QString &dirPath, const QString &accountId) const {
  if (dirPath.isEmpty() || accountId.isEmpty() || !QFileInfo::exists(dirPath)) return;
  QSaveFile f(QDir(dirPath).filePath(QLatin1String(kMarkerFileName)));
  if (f.open(QIODevice::WriteOnly | QIODevice::Text)) {
    f.write((accountId + QStringLiteral("\n")).toUtf8());
    f.commit();
  }
}

QString DriveManager::readFolderMarker(const QString &dirPath) const {
  QFile f(QDir(dirPath).filePath(QLatin1String(kMarkerFileName)));
  if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) return {};
  return QString::fromUtf8(f.readAll()).trimmed();
}

QString DriveManager::findRenamedFolderForId(const QString &accountId, const QString &expectedPath) const {
  if (accountId.isEmpty()) return {};
  const QString cleanExpected = QDir::cleanPath(expectedPath);
  const QString parentPath = QFileInfo(cleanExpected).absolutePath();
  QDir root(parentPath.isEmpty() ? m_rootDir : parentPath);
  const QFileInfoList subdirs = root.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
  for (const QFileInfo &entry : subdirs) {
    const QString candidate = QDir::cleanPath(entry.absoluteFilePath());
    if (candidate == cleanExpected) continue;
    if (readFolderMarker(candidate) == accountId) {
      return candidate;
    }
  }
  return {};
}

bool DriveManager::verifyBisyncFolderPresent(Account &acc) {
  if (acc.mode != QStringLiteral("bisync")) return true;

  const bool dirOk = QFileInfo::exists(acc.localPath) && QFileInfo(acc.localPath).isDir();
  const QString marker = dirOk ? readFolderMarker(acc.localPath) : QString();
  if (dirOk && (marker.isEmpty() || marker == acc.id)) {
    if (marker.isEmpty()) writeFolderMarker(acc.localPath, acc.id);
    acc.folderMissing = false;
    acc.detectedRenamedPath.clear();
    acc.detectedRenamedName.clear();
    return true;
  }

  acc.folderMissing = true;
  const QString found = findRenamedFolderForId(acc.id, acc.localPath);
  acc.detectedRenamedPath = found;
  acc.detectedRenamedName = found.isEmpty() ? QString() : QFileInfo(found).fileName();
  return false;
}

void DriveManager::scanFolderIntegrity() {
  bool changed = false;
  for (auto &acc : m_accounts) {
    if (acc.mode != QStringLiteral("bisync") || acc.busy) continue;
    const bool prevMissing = acc.folderMissing;
    const QString prevFound = acc.detectedRenamedPath;

    const bool ok = verifyBisyncFolderPresent(acc);
    if (!ok) {
      if (!prevMissing) {
        acc.lastStatus = QStringLiteral("error");
        acc.lastSummary = acc.detectedRenamedName.isEmpty()
                              ? QStringLiteral("Carpeta local no encontrada. Sincronización pausada por seguridad.")
                              : QStringLiteral("Detectado cambio de nombre a '%1'. Sincronización pausada por seguridad.").arg(acc.detectedRenamedName);
        appendAccountLog(acc, QStringLiteral("⚠ ") + acc.lastSummary);
        sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name), acc.lastSummary, true);
      }
    }

    if (acc.folderMissing != prevMissing || acc.detectedRenamedPath != prevFound) {
      changed = true;
    }
  }
  if (changed) emit accountsChanged();
}

QString DriveManager::readRemoteAccessToken(const QString &remoteWithColon) const {
  const QString remoteKey = sanitizeRemote(remoteWithColon);
  const QString rcloneBin = QStandardPaths::findExecutable(QStringLiteral("rclone"));
  if (rcloneBin.isEmpty()) return {};

  QProcess dumpProc;
  dumpProc.start(rcloneBin, {QStringLiteral("config"), QStringLiteral("dump")});
  if (!dumpProc.waitForFinished(3000) || dumpProc.exitCode() != 0) return {};

  const QJsonDocument doc = QJsonDocument::fromJson(dumpProc.readAllStandardOutput());
  if (!doc.isObject()) return {};
  const QJsonObject remObj = doc.object().value(remoteKey).toObject();
  const QString tokenStr = remObj.value(QStringLiteral("token")).toString();
  if (tokenStr.isEmpty()) return {};

  const QJsonDocument tokDoc = QJsonDocument::fromJson(tokenStr.toUtf8());
  if (!tokDoc.isObject()) return {};
  return tokDoc.object().value(QStringLiteral("access_token")).toString();
}

void DriveManager::refreshRemoteApiInfo() {
  m_remoteApiInfo.clear();
  if (!m_hasRclone) {
    applyRemoteApiFlags();
    return;
  }

  const QString rcloneBin = QStandardPaths::findExecutable(QStringLiteral("rclone"));
  if (rcloneBin.isEmpty()) {
    applyRemoteApiFlags();
    return;
  }

  QProcess dumpProc;
  dumpProc.start(rcloneBin, {QStringLiteral("config"), QStringLiteral("dump")});
  if (dumpProc.waitForFinished(3000) && dumpProc.exitCode() == 0) {
    const QJsonDocument doc = QJsonDocument::fromJson(dumpProc.readAllStandardOutput());
    if (doc.isObject()) {
      const QJsonObject rootObj = doc.object();
      for (auto it = rootObj.constBegin(); it != rootObj.constEnd(); ++it) {
        const QJsonObject remObj = it.value().toObject();
        if (remObj.value(QStringLiteral("type")).toString().compare(QStringLiteral("drive"), Qt::CaseInsensitive) != 0) {
          continue;
        }
        RemoteApiInfo info;
        info.clientId = remObj.value(QStringLiteral("client_id")).toString().trimmed();
        info.clientSecret = remObj.value(QStringLiteral("client_secret")).toString().trimmed();
        m_remoteApiInfo.insert(it.key(), info);
      }
    }
  }
  applyRemoteApiFlags();
}

void DriveManager::applyRemoteApiFlags() {
  for (auto &acc : m_accounts) {
    const QString key = sanitizeRemote(acc.remote);
    acc.hasCustomApi = m_remoteApiInfo.value(key).isCustom();
  }
}

bool DriveManager::hasSavedCustomApi() const {
  for (auto it = m_remoteApiInfo.constBegin(); it != m_remoteApiInfo.constEnd(); ++it) {
    if (it.value().isCustom() && !it.value().clientSecret.isEmpty()) return true;
  }
  return false;
}

QVariantMap DriveManager::getRemoteApiCredentials(const QString &remoteWithColon) const {
  const QString key = sanitizeRemote(remoteWithColon);
  const RemoteApiInfo info = m_remoteApiInfo.value(key);
  QVariantMap m;
  m.insert(QStringLiteral("hasCustomApi"), info.isCustom());
  m.insert(QStringLiteral("clientId"), info.clientId);
  m.insert(QStringLiteral("clientSecret"), info.clientSecret);
  return m;
}

QVariantMap DriveManager::firstSavedCustomApi() const {
  for (auto it = m_remoteApiInfo.constBegin(); it != m_remoteApiInfo.constEnd(); ++it) {
    if (it.value().isCustom() && !it.value().clientSecret.isEmpty()) {
      QVariantMap m;
      m.insert(QStringLiteral("remote"), it.key() + QStringLiteral(":"));
      m.insert(QStringLiteral("clientId"), it.value().clientId);
      m.insert(QStringLiteral("clientSecret"), it.value().clientSecret);
      return m;
    }
  }
  return {};
}

void DriveManager::fetchDriveUserEmail(const QString &remoteWithColon, const QString &accountId) {
  const QString token = readRemoteAccessToken(remoteWithColon);
  if (token.isEmpty()) return;

  const QString curlBin = QStandardPaths::findExecutable(QStringLiteral("curl"));
  if (curlBin.isEmpty()) return;

  auto *proc = new QProcess(this);
  connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, proc, remoteWithColon, accountId](int exitCode, QProcess::ExitStatus exitStatus) {
    const QByteArray body = proc->readAllStandardOutput();
    proc->deleteLater();
    if (exitStatus != QProcess::NormalExit || exitCode != 0) return;

    const QJsonDocument doc = QJsonDocument::fromJson(body);
    if (!doc.isObject()) return;
    const QString email = doc.object().value(QStringLiteral("user")).toObject().value(QStringLiteral("emailAddress")).toString().trimmed();
    if (email.isEmpty()) return;

    if (!accountId.isEmpty()) {
      const int idx = findAccountIndex(accountId);
      if (idx >= 0 && m_accounts[idx].email != email) {
        m_accounts[idx].email = email;
        saveConfig();
        emit accountsChanged();
      }
    }
    emit remoteEmailResolved(remoteWithColon, email);
  });

  proc->start(curlBin, {
    QStringLiteral("-sf"),
    QStringLiteral("--max-time"), QStringLiteral("8"),
    QStringLiteral("-K"), QStringLiteral("-"),
    QStringLiteral("https://www.googleapis.com/drive/v3/about?fields=user(emailAddress,displayName)")
  });
  if (proc->waitForStarted(1500)) {
    const QByteArray cfgLine = QByteArray("header = \"Authorization: Bearer ") + token.toUtf8() + QByteArray("\"\n");
    proc->write(cfgLine);
    proc->closeWriteChannel();
  } else {
    proc->deleteLater();
  }
}

void DriveManager::lookupRemoteEmail(const QString &remoteName) {
  if (!m_hasRclone) return;
  const QString norm = normalizeRemoteWithColon(remoteName);
  // Trigger lightweight rclone about first so rclone refreshes expired OAuth token if needed
  auto *proc = new QProcess(this);
  connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, proc, norm](int, QProcess::ExitStatus) {
    proc->deleteLater();
    fetchDriveUserEmail(norm, QString());
  });
  proc->start(QStringLiteral("/usr/bin/rclone"), {QStringLiteral("about"), norm, QStringLiteral("--json")});
}

void DriveManager::refreshAccountEmail(const QString &id) {
  const int idx = findAccountIndex(id);
  if (idx < 0 || !m_hasRclone) return;
  fetchDriveUserEmail(m_accounts[idx].remote, id);
}

QList<DriveManager::OpenProcInfo> DriveManager::findOpenProcesses(const QString &dirPath) const {
  QList<OpenProcInfo> found;
  const QString cleanDir = QDir::cleanPath(dirPath);
  if (cleanDir.isEmpty() || cleanDir == QStringLiteral("/") || cleanDir == QDir::homePath()) {
    return found;
  }
  const QString prefix = cleanDir + QStringLiteral("/");
  const qint64 selfPid = QCoreApplication::applicationPid();

  QDir procDir(QStringLiteral("/proc"));
  const QStringList pids = procDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
  for (const QString &pidStr : pids) {
    bool ok = false;
    const qint64 pid = pidStr.toLongLong(&ok);
    if (!ok || pid <= 1 || pid == selfPid) continue;

    bool matches = false;
    const QString cwd = QFileInfo(QStringLiteral("/proc/%1/cwd").arg(pidStr)).symLinkTarget();
    if (cwd == cleanDir || cwd.startsWith(prefix)) {
      matches = true;
    } else {
      QDir fdDir(QStringLiteral("/proc/%1/fd").arg(pidStr));
      const QStringList fds = fdDir.entryList(QDir::NoDotAndDotDot | QDir::AllEntries | QDir::System);
      for (const QString &fd : fds) {
        const QString target = QFileInfo(fdDir.filePath(fd)).symLinkTarget();
        if (target == cleanDir || target.startsWith(prefix)) {
          matches = true;
          break;
        }
      }
    }
    if (!matches) continue;

    QString comm = pidStr;
    QFile cf(QStringLiteral("/proc/%1/comm").arg(pidStr));
    if (cf.open(QIODevice::ReadOnly | QIODevice::Text)) {
      const QString raw = QString::fromUtf8(cf.readAll()).trimmed();
      if (!raw.isEmpty()) comm = raw;
    }
    if (comm == QStringLiteral("rclone") || comm == QStringLiteral("fusermount3")) continue;
    found.append({pid, comm});
  }
  return found;
}

QStringList DriveManager::openProcessesForAccount(const QString &id) const {
  const int idx = findAccountIndex(id);
  if (idx < 0) return {};
  const auto procs = findOpenProcesses(m_accounts[idx].localPath);
  QSet<QString> uniqueNames;
  for (const auto &p : procs) uniqueNames.insert(p.name);
  QStringList sorted = uniqueNames.values();
  sorted.sort(Qt::CaseInsensitive);
  return sorted;
}

bool DriveManager::closeProcessesGracefully(const QString &dirPath, QStringList *stillOpenOut) const {
  const auto procs = findOpenProcesses(dirPath);
  if (procs.isEmpty()) return true;

  for (const auto &p : procs) {
    ::kill(static_cast<pid_t>(p.pid), SIGTERM);
  }

  QElapsedTimer timer;
  timer.start();
  while (timer.elapsed() < 4500) {
    QThread::msleep(150);
    if (findOpenProcesses(dirPath).isEmpty()) return true;
  }

  const auto remaining = findOpenProcesses(dirPath);
  if (stillOpenOut) {
    QSet<QString> names;
    for (const auto &p : remaining) names.insert(p.name);
    *stillOpenOut = names.values();
  }
  return remaining.isEmpty();
}

bool DriveManager::flushAndUnmountSync(const Account &acc, int timeoutMs) const {
  const QString unit = QStringLiteral("omagdrive-mount-%1.service").arg(acc.id);
  runSystemctl({QStringLiteral("--user"), QStringLiteral("stop"), unit});

  QElapsedTimer timer;
  timer.start();
  while (isPathMounted(acc.localPath) && timer.elapsed() < timeoutMs) {
    QThread::msleep(200);
  }

  if (isPathMounted(acc.localPath)) {
    const QString fuseBin = QStandardPaths::findExecutable(QStringLiteral("fusermount3"));
    if (!fuseBin.isEmpty()) {
      QProcess::execute(fuseBin, {QStringLiteral("-u"), acc.localPath});
      QThread::msleep(300);
    }
  }
  return !isPathMounted(acc.localPath);
}

int DriveManager::runBisyncBlocking(const Account &acc, const QString &mode, QString *outputOut) const {
  if (!QFileInfo::exists(acc.localPath)) return 98;
  QStringList args;
  const QString lockFile = QStringLiteral("/tmp/omagdrive-%1.lock").arg(acc.id);
  args << QStringLiteral("-E") << QStringLiteral("99") << QStringLiteral("-n") << lockFile
       << QStringLiteral("/usr/bin/rclone") << QStringLiteral("bisync")
       << acc.remote << acc.localPath
       << QStringLiteral("--check-first") << QStringLiteral("--verbose") << QStringLiteral("--fast-list")
       << QStringLiteral("--exclude") << QLatin1String(kMarkerFileName);
  for (const QString &pattern : acc.excludes) {
    args << QStringLiteral("--exclude") << pattern;
  }
  if (mode == QStringLiteral("dry-run")) args << QStringLiteral("--dry-run");
  if (mode == QStringLiteral("resync")) args << QStringLiteral("--resync");

  QProcess proc;
  proc.setProcessChannelMode(QProcess::MergedChannels);
  proc.start(QStringLiteral("/usr/bin/flock"), args);
  proc.waitForFinished(-1);
  if (outputOut) *outputOut = QString::fromUtf8(proc.readAllStandardOutput());
  return proc.exitStatus() == QProcess::NormalExit ? proc.exitCode() : 1;
}

bool DriveManager::clearFolderContentsSafely(const QString &dirPath) const {
  const QString clean = QDir::cleanPath(dirPath);
  const QString home = QDir::cleanPath(QDir::homePath());
  if (clean.isEmpty() || clean == QStringLiteral("/") || clean == home || clean == QDir::cleanPath(m_rootDir)) {
    return false;
  }
  if (isPathMounted(clean)) return false;

  QDir dir(clean);
  if (!dir.exists()) return QDir().mkpath(clean);

  const QFileInfoList entries = dir.entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
  for (const QFileInfo &entry : entries) {
    if (entry.isDir() && !entry.isSymLink()) {
      if (!QDir(entry.absoluteFilePath()).removeRecursively()) return false;
    } else {
      if (!QFile::remove(entry.absoluteFilePath())) return false;
    }
  }
  return true;
}

void DriveManager::refreshEnvironment() {
  const QString rcloneBin = QStandardPaths::findExecutable(QStringLiteral("rclone"));
  const QString fuseBin = QStandardPaths::findExecutable(QStringLiteral("fusermount3"));
  m_hasRclone = !rcloneBin.isEmpty();
  m_hasFuse3 = !fuseBin.isEmpty();
  m_rcloneVersion.clear();
  m_existingRemotes.clear();

  if (m_hasRclone) {
    QProcess verProc;
    verProc.start(rcloneBin, {QStringLiteral("version")});
    if (verProc.waitForFinished(3000)) {
      const QString firstLine = QString::fromUtf8(verProc.readAllStandardOutput()).section('\n', 0, 0).trimmed();
      m_rcloneVersion = firstLine;
    }

    QProcess listProc;
    listProc.start(rcloneBin, {QStringLiteral("listremotes"), QStringLiteral("--long")});
    if (listProc.waitForFinished(3000)) {
      const QStringList lines = QString::fromUtf8(listProc.readAllStandardOutput()).split('\n', Qt::SkipEmptyParts);
      for (const QString &line : lines) {
        const QStringList cols = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (cols.size() >= 2 && cols[1].compare(QStringLiteral("drive"), Qt::CaseInsensitive) == 0) {
          m_existingRemotes.append(cols[0]);
        }
      }
    }
  }

  refreshRemoteApiInfo();
  emit environmentChanged();
  emit accountsChanged();
}

void DriveManager::installDependencies() {
  QStringList pkgs;
  if (!m_hasRclone) pkgs << QStringLiteral("rclone");
  if (!m_hasFuse3) pkgs << QStringLiteral("fuse3");
  if (pkgs.isEmpty()) {
    setBanner(QStringLiteral("Todas las dependencias (rclone y fuse3) ya están instaladas."));
    return;
  }

  const QString cmd = QStringLiteral("sudo pacman -S --needed ") + pkgs.join(' ')
                      + QStringLiteral("; echo; read -p 'Presiona Enter para cerrar...'");

  const QString termBin = QStandardPaths::findExecutable(QStringLiteral("xdg-terminal-exec"));
  if (!termBin.isEmpty()) {
    QProcess::startDetached(termBin, {QStringLiteral("bash"), QStringLiteral("-c"), cmd});
  } else {
    const QString ghostty = QStandardPaths::findExecutable(QStringLiteral("ghostty"));
    const QString alacritty = QStandardPaths::findExecutable(QStringLiteral("alacritty"));
    if (!ghostty.isEmpty()) {
      QProcess::startDetached(ghostty, {QStringLiteral("-e"), QStringLiteral("bash"), QStringLiteral("-c"), cmd});
    } else if (!alacritty.isEmpty()) {
      QProcess::startDetached(alacritty, {QStringLiteral("-e"), QStringLiteral("bash"), QStringLiteral("-c"), cmd});
    }
  }
  setBanner(QStringLiteral("Instalando dependencias en terminal. Al terminar, pulsa 'Reverificar'."));
}

void DriveManager::startOAuthConnect(const QString &remoteName, const QString &clientId, const QString &clientSecret) {
  if (!m_hasRclone) {
    emit oauthFinished(false, QString(), QStringLiteral("Instala rclone primero."));
    return;
  }
  const QString cid = clientId.trimmed();
  const QString csec = clientSecret.trimmed();
  if (cid.isEmpty() != csec.isEmpty()) {
    emit oauthFinished(
      false,
      QString(),
      QStringLiteral("Completa tanto el Client ID como el Client Secret, o elige Correo y contraseña para usar la API global de rclone.")
    );
    return;
  }

  cancelOAuth();

  const QString cleanName = remoteName.trimmed().isEmpty()
                                ? nextAvailableRemoteName()
                                : sanitizeRemote(remoteName);
  const bool usingCustomApi = !cid.isEmpty();
  m_oauthRemote = cleanName + QStringLiteral(":");
  m_oauthStatus = usingCustomApi
                      ? QStringLiteral("Abriendo navegador con tu API propia para autorizar '%1'…").arg(cleanName)
                      : QStringLiteral("Abriendo navegador para autorizar '%1'…").arg(cleanName);

  m_oauthProc = new QProcess(this);
  m_oauthProc->setProcessChannelMode(QProcess::MergedChannels);

  connect(m_oauthProc, &QProcess::readyReadStandardOutput, this, [this]() {
    if (!m_oauthProc) return;
    const QString chunk = QString::fromUtf8(m_oauthProc->readAllStandardOutput()).trimmed();
    if (chunk.contains(QStringLiteral("http://127.0.0.1"))) {
      m_oauthStatus = QStringLiteral("Completa el inicio de sesión de Google en tu navegador…");
      emit oauthChanged();
    }
  });

  connect(m_oauthProc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, cleanName, usingCustomApi](int exitCode, QProcess::ExitStatus exitStatus) {
    QString output;
    if (m_oauthProc) {
      output = QString::fromUtf8(m_oauthProc->readAllStandardOutput()).trimmed();
      m_oauthProc->deleteLater();
      m_oauthProc = nullptr;
    }

    const bool ok = (exitStatus == QProcess::NormalExit && exitCode == 0);
    if (ok) {
      m_oauthStatus = usingCustomApi
                          ? QStringLiteral("Cuenta conectada con tu API propia como %1:").arg(cleanName)
                          : QStringLiteral("Cuenta conectada como %1:").arg(cleanName);
      refreshEnvironment();
      lookupRemoteEmail(cleanName + QStringLiteral(":"));
    } else {
      m_oauthStatus = QStringLiteral("No se completó la autorización (%1).").arg(output.left(120));
    }
    emit oauthChanged();
    emit oauthFinished(ok, cleanName + QStringLiteral(":"), m_oauthStatus);
  });

  QStringList args = {
    QStringLiteral("config"), QStringLiteral("create"), cleanName, QStringLiteral("drive")
  };
  if (usingCustomApi) {
    args << QStringLiteral("client_id") << cid
         << QStringLiteral("client_secret") << csec;
  }

  m_oauthProc->start(QStringLiteral("rclone"), args);
  emit oauthChanged();
}

void DriveManager::startUpdateRemoteApi(const QString &accountId, const QString &clientId, const QString &clientSecret) {
  const int idx = findAccountIndex(accountId);
  if (idx < 0) {
    emit oauthFinished(false, QString(), QStringLiteral("Cuenta no encontrada."));
    return;
  }
  if (!m_hasRclone) {
    emit oauthFinished(false, QString(), QStringLiteral("Instala rclone primero."));
    return;
  }
  if (m_accounts[idx].busy) {
    emit oauthFinished(false, QString(), QStringLiteral("Espera a que termine la sincronización actual."));
    return;
  }

  const QString cid = clientId.trimmed();
  const QString csec = clientSecret.trimmed();
  if (cid.isEmpty() != csec.isEmpty()) {
    emit oauthFinished(
      false,
      m_accounts[idx].remote,
      QStringLiteral("Completa tanto el Client ID como el Client Secret, o deja ambos vacíos para usar la API global de rclone.")
    );
    return;
  }

  cancelOAuth();

  const QString remoteKey = sanitizeRemote(m_accounts[idx].remote);
  const bool usingCustomApi = !cid.isEmpty();
  m_oauthRemote = m_accounts[idx].remote;
  m_oauthStatus = usingCustomApi
                      ? QStringLiteral("Abriendo navegador para autorizar tu API propia en '%1'…").arg(remoteKey)
                      : QStringLiteral("Abriendo navegador para cambiar '%1' a la API global de rclone…").arg(remoteKey);

  m_oauthProc = new QProcess(this);
  m_oauthProc->setProcessChannelMode(QProcess::MergedChannels);

  connect(m_oauthProc, &QProcess::readyReadStandardOutput, this, [this]() {
    if (!m_oauthProc) return;
    const QString chunk = QString::fromUtf8(m_oauthProc->readAllStandardOutput()).trimmed();
    if (chunk.contains(QStringLiteral("http://127.0.0.1"))) {
      m_oauthStatus = QStringLiteral("Completa la autorización en tu navegador…");
      emit oauthChanged();
    }
  });

  connect(m_oauthProc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, accountId, remoteKey, usingCustomApi](int exitCode, QProcess::ExitStatus exitStatus) {
    QString output;
    if (m_oauthProc) {
      output = QString::fromUtf8(m_oauthProc->readAllStandardOutput()).trimmed();
      m_oauthProc->deleteLater();
      m_oauthProc = nullptr;
    }

    const bool ok = (exitStatus == QProcess::NormalExit && exitCode == 0);
    const int curIdx = findAccountIndex(accountId);
    if (ok) {
      m_oauthStatus = usingCustomApi
                          ? QStringLiteral("API propia activada correctamente en %1:").arg(remoteKey)
                          : QStringLiteral("Cambiado a API global de rclone en %1:").arg(remoteKey);
      refreshEnvironment();
      if (curIdx >= 0) {
        appendAccountLog(m_accounts[curIdx], QStringLiteral("✓ ") + m_oauthStatus);
        refreshQuota(accountId);
        refreshAccountEmail(accountId);
      }
      setBanner(m_oauthStatus);
    } else {
      m_oauthStatus = QStringLiteral("No se pudo actualizar la API (%1).").arg(output.left(120));
      if (curIdx >= 0) {
        appendAccountLog(m_accounts[curIdx], QStringLiteral("✗ ") + m_oauthStatus);
      }
    }
    emit oauthChanged();
    emit oauthFinished(ok, remoteKey + QStringLiteral(":"), m_oauthStatus);
  });

  // Always pass both keys so clearing them reverts cleanly to rclone's default client_id
  m_oauthProc->start(QStringLiteral("rclone"), {
    QStringLiteral("config"), QStringLiteral("update"), remoteKey,
    QStringLiteral("client_id"), cid,
    QStringLiteral("client_secret"), csec
  });
  emit oauthChanged();
}

void DriveManager::cancelOAuth() {
  if (!m_oauthProc) return;
  m_oauthProc->kill();
  m_oauthProc->waitForFinished(500);
  m_oauthProc->deleteLater();
  m_oauthProc = nullptr;
  m_oauthStatus.clear();
  emit oauthChanged();
}

QString DriveManager::suggestedLocalPath(const QString &accountName) const {
  return resolveAccountPath(QString(), accountName);
}

QString DriveManager::resolveAccountPath(const QString &baseLocation, const QString &accountName) const {
  const QString cleanAcc = sanitizeFolderName(accountName);
  const QString leaf = cleanAcc.isEmpty() ? QStringLiteral("MiDrive") : cleanAcc;

  QString base = baseLocation.trimmed();
  if (base.isEmpty() || base == QStringLiteral("~")) {
    base = QDir::homePath();
  } else if (base.startsWith(QStringLiteral("~/"))) {
    base = QDir::homePath() + base.mid(1);
  }
  base = QDir::cleanPath(base);

  QString omagdriveRoot;
  if (QFileInfo(base).fileName() == QStringLiteral("OmaGDrive")) {
    omagdriveRoot = base;
  } else if (base == QStringLiteral("/")) {
    omagdriveRoot = QStringLiteral("/OmaGDrive");
  } else {
    omagdriveRoot = base + QStringLiteral("/OmaGDrive");
  }
  return omagdriveRoot + QStringLiteral("/") + leaf;
}

QString DriveManager::urlToLocalPath(const QString &urlStr) const {
  const QUrl url(urlStr);
  if (url.isLocalFile()) return QDir::cleanPath(url.toLocalFile());
  return QDir::cleanPath(urlStr.trimmed());
}

QString DriveManager::addAccount(
    const QString &name,
    const QString &remote,
    const QString &mode,
    int intervalMinutes,
    bool autoEnabled,
    const QString &customLocalPath,
    bool runInitialAction,
    const QString &knownEmail) {
  Account acc;
  const QString cleanName = sanitizeFolderName(name);
  acc.name = cleanName.isEmpty() ? QStringLiteral("MiDrive") : cleanName;
  acc.email = knownEmail.trimmed();

  QString baseId = slugify(acc.name);
  QString id = baseId;
  int suffix = 2;
  while (findAccountIndex(id) >= 0) {
    id = QStringLiteral("%1-%2").arg(baseId).arg(suffix++);
  }
  acc.id = id;
  acc.remote = normalizeRemoteWithColon(remote);
  const QString rawCustom = customLocalPath.trimmed();
  if (rawCustom.isEmpty()) {
    acc.localPath = resolveAccountPath(QString(), acc.name);
  } else {
    QString expanded = rawCustom;
    if (expanded.startsWith(QStringLiteral("~/"))) {
      expanded = QDir::homePath() + expanded.mid(1);
    }
    expanded = QDir::cleanPath(expanded);
    // Always guarantee the .../OmaGDrive/<accountName> structure
    const QString parentName = QFileInfo(QFileInfo(expanded).absolutePath()).fileName();
    if (parentName == QStringLiteral("OmaGDrive")) {
      acc.localPath = expanded;
    } else {
      acc.localPath = resolveAccountPath(expanded, acc.name);
    }
  }
  acc.mode = (mode == QStringLiteral("mount")) ? QStringLiteral("mount") : QStringLiteral("bisync");
  acc.intervalMinutes = qBound(5, intervalMinutes, 1440);
  acc.autoEnabled = autoEnabled;
  acc.lastSummary = acc.mode == QStringLiteral("mount")
                        ? QStringLiteral("Listo para montar en la nube")
                        : QStringLiteral("Listo para primera sincronización");

  QDir().mkpath(m_rootDir);
  QDir().mkpath(acc.localPath);
  if (acc.mode == QStringLiteral("bisync")) {
    writeFolderMarker(acc.localPath, acc.id);
  }
  ensureFileManagerBookmark();

  m_accounts.append(acc);
  applyRemoteApiFlags();
  m_selectedAccountId = acc.id;
  saveConfig();
  syncSystemdUnitsFor(acc);

  emit accountsChanged();
  emit selectedAccountIdChanged();

  refreshQuota(acc.id);
  if (acc.email.isEmpty()) refreshAccountEmail(acc.id);
  if (runInitialAction) {
    if (acc.mode == QStringLiteral("mount")) {
      mountAccount(acc.id);
    } else {
      syncAccount(acc.id, QStringLiteral("resync"));
    }
  }
  return acc.id;
}

QString DriveManager::renameAccount(const QString &id, const QString &newName, bool closeOpenProcesses) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return QStringLiteral("Cuenta no encontrada.");
  if (m_accounts[idx].busy) return QStringLiteral("Espera a que termine la sincronización actual.");

  const QString clean = sanitizeFolderName(newName);
  if (clean.isEmpty()) return QStringLiteral("Escribe un nombre válido para la carpeta.");

  Account &acc = m_accounts[idx];
  if (clean == acc.name) return {};

  const QString parentDir = QFileInfo(acc.localPath).absolutePath();
  const QString nextPath = QDir(parentDir).filePath(clean);
  if (QDir::cleanPath(nextPath) != QDir::cleanPath(acc.localPath) && QFileInfo::exists(nextPath)) {
    return QStringLiteral("Ya existe una carpeta llamada '%1'.").arg(clean);
  }

  // Close open processes safely before touching mount or folder name
  QStringList stillOpen;
  if (closeOpenProcesses) {
    if (!closeProcessesGracefully(acc.localPath, &stillOpen)) {
      return QStringLiteral("Cierra primero los archivos abiertos (%1).").arg(stillOpen.join(QStringLiteral(", ")));
    }
  } else if (!openProcessesForAccount(id).isEmpty()) {
    return QStringLiteral("Hay archivos abiertos en esta carpeta.");
  }

  const bool wasMounted = isPathMounted(acc.localPath);
  if (wasMounted) {
    if (!flushAndUnmountSync(acc, 20000)) {
      return QStringLiteral("No se pudo desmontar la unidad para renombrarla.");
    }
    acc.mounted = false;
  }

  // Pause timers while renaming
  removeSystemdUnitsFor(acc.id);

  if (QFileInfo::exists(acc.localPath) && QDir::cleanPath(nextPath) != QDir::cleanPath(acc.localPath)) {
    if (!QDir().rename(acc.localPath, nextPath)) {
      syncSystemdUnitsFor(acc);
      if (wasMounted) mountAccount(id);
      return QStringLiteral("No se pudo renombrar la carpeta en disco.");
    }
  } else {
    QDir().mkpath(nextPath);
  }

  acc.name = clean;
  acc.localPath = nextPath;
  acc.folderMissing = false;
  acc.detectedRenamedPath.clear();
  acc.detectedRenamedName.clear();
  if (acc.mode == QStringLiteral("bisync")) {
    writeFolderMarker(acc.localPath, acc.id);
  }
  acc.lastSummary = QStringLiteral("Carpeta renombrada a '%1'").arg(clean);
  appendAccountLog(acc, QStringLiteral("✓ Renombrada con seguridad a %1").arg(nextPath));
  saveConfig();
  syncSystemdUnitsFor(acc);
  emit accountsChanged();

  if (acc.mode == QStringLiteral("mount")) {
    if (wasMounted) mountAccount(id);
  } else {
    // Rebuild rclone bisync path listing cleanly without re-downloading identical files
    syncAccount(id, QStringLiteral("resync"));
  }
  return {};
}

QString DriveManager::adoptRenamedFolder(const QString &id) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return QStringLiteral("Cuenta no encontrada.");
  Account &acc = m_accounts[idx];

  const QString found = findRenamedFolderForId(acc.id, acc.localPath);
  if (found.isEmpty() || !QFileInfo::exists(found)) {
    return QStringLiteral("No se encontró la carpeta renombrada.");
  }

  const QString nextName = QFileInfo(found).fileName();
  removeSystemdUnitsFor(acc.id);
  acc.name = nextName;
  acc.localPath = found;
  acc.folderMissing = false;
  acc.detectedRenamedPath.clear();
  acc.detectedRenamedName.clear();
  acc.lastStatus = QStringLiteral("ok");
  acc.lastSummary = QStringLiteral("Nueva ruta adoptada: %1").arg(nextName);
  appendAccountLog(acc, QStringLiteral("✓ Ruta actualizada a %1. Reconstruyendo índice…").arg(found));
  saveConfig();
  syncSystemdUnitsFor(acc);
  emit accountsChanged();

  syncAccount(id, QStringLiteral("resync"));
  return {};
}

void DriveManager::removeAccount(const QString &id, bool deleteLocalFiles) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;

  const Account acc = m_accounts.at(idx);
  if (acc.mounted) flushAndUnmountSync(acc, 15000);
  if (m_syncProcs.contains(id)) {
    QProcess *p = m_syncProcs.take(id);
    if (p) {
      p->kill();
      p->deleteLater();
    }
  }
  removeSystemdUnitsFor(id);

  if (deleteLocalFiles && !acc.localPath.isEmpty() && acc.localPath.startsWith(m_rootDir + QStringLiteral("/"))) {
    QDir(acc.localPath).removeRecursively();
  }

  m_accounts.removeAt(idx);
  if (m_selectedAccountId == id) {
    m_selectedAccountId = m_accounts.isEmpty() ? QString() : m_accounts.first().id;
    emit selectedAccountIdChanged();
  }
  saveConfig();
  emit accountsChanged();
}

void DriveManager::updateAccountMode(const QString &id, const QString &mode) {
  switchAccountModeSafe(id, mode, true);
}

void DriveManager::switchAccountModeSafe(const QString &id, const QString &targetMode, bool closeOpenProcesses) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;
  const QString nextMode = (targetMode == QStringLiteral("mount")) ? QStringLiteral("mount") : QStringLiteral("bisync");
  if (m_accounts[idx].mode == nextMode || m_accounts[idx].busy) return;

  Account &acc = m_accounts[idx];

  if (nextMode == QStringLiteral("bisync")) {
    acc.busy = true;
    acc.busyMode = QStringLiteral("switch-to-bisync");
    resetAccountProgress(acc);
    acc.logLines.clear();
    appendAccountLog(acc, QStringLiteral("Preparando cambio seguro a Copia local (Bisync)…"));
    emit accountsChanged();

    QStringList stillOpen;
    if (closeOpenProcesses) {
      const QStringList openNames = openProcessesForAccount(id);
      if (!openNames.isEmpty()) {
        appendAccountLog(acc, QStringLiteral("Cerrando archivos abiertos (%1)…").arg(openNames.join(QStringLiteral(", "))));
        emit accountsChanged();
        if (!closeProcessesGracefully(acc.localPath, &stillOpen)) {
          acc.busy = false;
          acc.busyMode.clear();
          acc.lastStatus = QStringLiteral("error");
          acc.lastSummary = QStringLiteral("Cambio cancelado: cierra manualmente %1 para no perder datos.").arg(stillOpen.join(QStringLiteral(", ")));
          appendAccountLog(acc, QStringLiteral("✗ ") + acc.lastSummary);
          sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name), acc.lastSummary, true);
          emit accountsChanged();
          return;
        }
      }
    } else if (!openProcessesForAccount(id).isEmpty()) {
      acc.busy = false;
      acc.busyMode.clear();
      acc.lastSummary = QStringLiteral("Cierra los archivos abiertos antes de cambiar de modo.");
      appendAccountLog(acc, QStringLiteral("✗ Hay archivos abiertos en la unidad."));
      emit accountsChanged();
      return;
    }

    if (isPathMounted(acc.localPath)) {
      appendAccountLog(acc, QStringLiteral("Subiendo cambios pendientes de caché VFS y desmontando unidad…"));
      emit accountsChanged();
      if (!flushAndUnmountSync(acc, 25000)) {
        acc.busy = false;
        acc.busyMode.clear();
        acc.lastStatus = QStringLiteral("error");
        acc.lastSummary = QStringLiteral("No se pudo desmontar con seguridad (aún en uso). Sin cambios aplicados.");
        appendAccountLog(acc, QStringLiteral("✗ Desmontaje abortado para proteger tus datos."));
        sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name), acc.lastSummary, true);
        emit accountsChanged();
        return;
      }
    }

    acc.mounted = false;
    acc.busy = false;
    acc.busyMode.clear();
    removeSystemdUnitsFor(id);
    QDir().mkpath(acc.localPath);
    writeFolderMarker(acc.localPath, acc.id);
    acc.mode = QStringLiteral("bisync");
    acc.folderMissing = false;
    acc.lastSummary = QStringLiteral("Unidad vaciada en Drive. Iniciando copia local inicial…");
    saveConfig();
    syncSystemdUnitsFor(acc);
    emit accountsChanged();

    syncAccount(id, QStringLiteral("resync"));
    return;
  }

  // Local Bisync -> Cloud Mount
  if (!m_hasFuse3) {
    setBanner(QStringLiteral("Instala fuse3 antes de cambiar a modo nube."));
    return;
  }
  if (!verifyBisyncFolderPresent(acc)) {
    acc.lastStatus = QStringLiteral("error");
    acc.lastSummary = QStringLiteral("No se encuentra la carpeta local para hacer la sincronización final.");
    emit accountsChanged();
    return;
  }

  acc.busy = true;
  acc.busyMode = QStringLiteral("switch-to-mount");
  resetAccountProgress(acc);
  acc.logLines.clear();
  appendAccountLog(acc, QStringLiteral("Preparando cambio seguro a Modo nube (bajo demanda)…"));
  emit accountsChanged();

  QStringList stillOpen;
  if (closeOpenProcesses) {
    const QStringList openNames = openProcessesForAccount(id);
    if (!openNames.isEmpty()) {
      appendAccountLog(acc, QStringLiteral("Cerrando archivos abiertos (%1)…").arg(openNames.join(QStringLiteral(", "))));
      emit accountsChanged();
      if (!closeProcessesGracefully(acc.localPath, &stillOpen)) {
        acc.busy = false;
        acc.busyMode.clear();
        acc.lastStatus = QStringLiteral("error");
        acc.lastSummary = QStringLiteral("Cambio cancelado: cierra %1 antes de liberar la copia local.").arg(stillOpen.join(QStringLiteral(", ")));
        appendAccountLog(acc, QStringLiteral("✗ ") + acc.lastSummary);
        emit accountsChanged();
        return;
      }
    }
  }

  appendAccountLog(acc, QStringLiteral("Ejecutando sincronización final hacia Google Drive…"));
  emit accountsChanged();

  QStringList args;
  const QString lockFile = QStringLiteral("/tmp/omagdrive-%1.lock").arg(acc.id);
  args << QStringLiteral("-E") << QStringLiteral("99") << QStringLiteral("-n") << lockFile
       << QStringLiteral("/usr/bin/rclone") << QStringLiteral("bisync")
       << acc.remote << acc.localPath
       << QStringLiteral("--check-first") << QStringLiteral("--verbose") << QStringLiteral("--fast-list")
       << QStringLiteral("--exclude") << QLatin1String(kMarkerFileName)
       << QStringLiteral("--stats=1s") << QStringLiteral("--stats-one-line") << QStringLiteral("--stats-log-level=NOTICE");
  for (const QString &pattern : acc.excludes) {
    args << QStringLiteral("--exclude") << pattern;
  }

  auto *proc = new QProcess(this);
  proc->setProcessChannelMode(QProcess::MergedChannels);
  m_syncProcs.insert(id, proc);

  connect(proc, &QProcess::readyReadStandardOutput, this, [this, id, proc]() {
    const int i = findAccountIndex(id);
    if (i < 0) return;
    for (const QString &l : QString::fromUtf8(proc->readAllStandardOutput()).split('\n', Qt::SkipEmptyParts)) {
      parseRcloneProgressLine(m_accounts[i], l);
    }
    emit accountsChanged();
  });

  connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, id, proc](int exitCode, QProcess::ExitStatus exitStatus) {
    m_syncProcs.remove(id);
    const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
    proc->deleteLater();

    const int i = findAccountIndex(id);
    if (i < 0) return;
    Account &a = m_accounts[i];
    for (const QString &l : tail.split('\n', Qt::SkipEmptyParts)) parseRcloneProgressLine(a, l);
    a.busy = false;
    a.busyMode.clear();
    resetAccountProgress(a);

    if (exitStatus != QProcess::NormalExit || exitCode != 0) {
      a.lastStatus = QStringLiteral("error");
      a.lastSummary = QStringLiteral("Cambio cancelado: la sincronización final falló (código %1). Tus archivos locales siguen intactos.").arg(exitCode);
      appendAccountLog(a, QStringLiteral("✗ Abortado para evitar pérdida de datos."));
      sendNotification(QStringLiteral("OmaGDrive · %1").arg(a.name), a.lastSummary, true);
      saveConfig();
      emit accountsChanged();
      return;
    }

    appendAccountLog(a, QStringLiteral("✓ Cambios asegurados en Google Drive. Liberando copia local…"));
    if (!clearFolderContentsSafely(a.localPath)) {
      a.lastStatus = QStringLiteral("error");
      a.lastSummary = QStringLiteral("No se pudo limpiar la carpeta local antes de montar.");
      appendAccountLog(a, QStringLiteral("✗ ") + a.lastSummary);
      emit accountsChanged();
      return;
    }

    removeSystemdUnitsFor(id);
    a.mode = QStringLiteral("mount");
    a.lastStatus = QStringLiteral("ok");
    a.lastSyncMs = QDateTime::currentMSecsSinceEpoch();
    a.lastSummary = QStringLiteral("Montando unidad en la nube…");
    saveConfig();
    syncSystemdUnitsFor(a);
    emit accountsChanged();

    mountAccount(id);
  });

  proc->start(QStringLiteral("/usr/bin/flock"), args);
}

void DriveManager::updateAccountSchedule(const QString &id, bool autoEnabled, int intervalMinutes) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;
  m_accounts[idx].autoEnabled = autoEnabled;
  m_accounts[idx].intervalMinutes = qBound(5, intervalMinutes, 1440);
  saveConfig();
  syncSystemdUnitsFor(m_accounts[idx]);
  emit accountsChanged();
}

void DriveManager::updateAccountExcludes(const QString &id, const QString &excludesText) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;
  QStringList list;
  for (const QString &raw : excludesText.split('\n')) {
    const QString cleaned = raw.trimmed();
    if (!cleaned.isEmpty()) list.append(cleaned);
  }
  m_accounts[idx].excludes = list;
  saveConfig();
  syncSystemdUnitsFor(m_accounts[idx]);
  emit accountsChanged();
}

void DriveManager::syncAccount(const QString &id, const QString &mode) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;
  if (!m_hasRclone) {
    setBanner(QStringLiteral("No se encontró rclone instalado."));
    return;
  }
  if (m_accounts[idx].busy) return;

  Account &acc = m_accounts[idx];

  // CRITICAL SAFETY GUARD: Never recreate a missing folder during bisync!
  if (!verifyBisyncFolderPresent(acc)) {
    acc.lastStatus = QStringLiteral("error");
    acc.lastSummary = acc.detectedRenamedName.isEmpty()
                          ? QStringLiteral("Carpeta local no encontrada (%1). Sincronización abortada por seguridad.").arg(acc.localPath)
                          : QStringLiteral("La carpeta fue renombrada a '%1'. Usa 'Adoptar nuevo nombre' antes de sincronizar.").arg(acc.detectedRenamedName);
    appendAccountLog(acc, QStringLiteral("⚠ ") + acc.lastSummary);
    sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name), acc.lastSummary, true);
    saveConfig();
    emit accountsChanged();
    return;
  }

  const QString effectiveMode = (mode == QStringLiteral("dry-run") || mode == QStringLiteral("resync"))
                                    ? mode
                                    : QStringLiteral("bisync");
  acc.busy = true;
  acc.busyMode = effectiveMode;
  resetAccountProgress(acc);
  acc.logLines.clear();
  appendAccountLog(acc, effectiveMode == QStringLiteral("dry-run")
                            ? QStringLiteral("Iniciando simulación (--dry-run)…")
                            : (effectiveMode == QStringLiteral("resync")
                                   ? QStringLiteral("Iniciando descarga y sincronización inicial (--resync)…")
                                   : QStringLiteral("Iniciando sincronización bidireccional…")));
  acc.lastSummary = effectiveMode == QStringLiteral("dry-run")
                        ? QStringLiteral("Simulando cambios…")
                        : (effectiveMode == QStringLiteral("resync")
                               ? QStringLiteral("Descargando y sincronizando datos…")
                               : QStringLiteral("Sincronizando…"));
  emit accountsChanged();

  QStringList args;
  const QString lockFile = QStringLiteral("/tmp/omagdrive-%1.lock").arg(acc.id);
  args << QStringLiteral("-E") << QStringLiteral("99") << QStringLiteral("-n") << lockFile
       << QStringLiteral("/usr/bin/rclone") << QStringLiteral("bisync")
       << acc.remote << acc.localPath
       << QStringLiteral("--check-first") << QStringLiteral("--verbose") << QStringLiteral("--fast-list")
       << QStringLiteral("--exclude") << QLatin1String(kMarkerFileName)
       << QStringLiteral("--stats=1s") << QStringLiteral("--stats-one-line") << QStringLiteral("--stats-log-level=NOTICE");
  for (const QString &pattern : acc.excludes) {
    args << QStringLiteral("--exclude") << pattern;
  }
  if (effectiveMode == QStringLiteral("dry-run")) args << QStringLiteral("--dry-run");
  if (effectiveMode == QStringLiteral("resync")) args << QStringLiteral("--resync");

  auto *proc = new QProcess(this);
  proc->setProcessChannelMode(QProcess::MergedChannels);
  m_syncProcs.insert(id, proc);

  connect(proc, &QProcess::readyReadStandardOutput, this, [this, id, proc]() {
    const int i = findAccountIndex(id);
    if (i < 0) return;
    const QStringList lines = QString::fromUtf8(proc->readAllStandardOutput()).split('\n', Qt::SkipEmptyParts);
    for (const QString &l : lines) parseRcloneProgressLine(m_accounts[i], l);
    emit accountsChanged();
  });

  connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, id, effectiveMode, proc](int exitCode, QProcess::ExitStatus exitStatus) {
    m_syncProcs.remove(id);
    const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
    proc->deleteLater();

    const int i = findAccountIndex(id);
    if (i < 0) return;
    Account &a = m_accounts[i];
    for (const QString &l : tail.split('\n', Qt::SkipEmptyParts)) parseRcloneProgressLine(a, l);
    a.busy = false;
    a.busyMode.clear();
    resetAccountProgress(a);

    if (exitStatus == QProcess::NormalExit && exitCode == 0) {
      if (effectiveMode == QStringLiteral("dry-run")) {
        a.lastSummary = QStringLiteral("Simulación completada (sin cambios)");
        appendAccountLog(a, QStringLiteral("✓ Simulación terminada sin errores."));
        sendNotification(QStringLiteral("OmaGDrive · %1").arg(a.name), a.lastSummary, false);
      } else {
        a.lastStatus = QStringLiteral("ok");
        a.lastSyncMs = QDateTime::currentMSecsSinceEpoch();
        a.lastSummary = effectiveMode == QStringLiteral("resync")
                            ? QStringLiteral("Resync completado con éxito")
                            : QStringLiteral("Sincronizado correctamente");
        appendAccountLog(a, QStringLiteral("✓ Sincronización completada."));
        sendNotification(QStringLiteral("OmaGDrive · %1").arg(a.name), a.lastSummary, false);
        refreshQuota(id);
      }
    } else if (exitCode == 99) {
      a.lastSummary = QStringLiteral("Ya hay una sincronización en curso");
      appendAccountLog(a, QStringLiteral("Aviso: otra sincronización está usando el bloqueo."));
      sendNotification(QStringLiteral("OmaGDrive · %1").arg(a.name), a.lastSummary, false);
    } else {
      a.lastStatus = QStringLiteral("error");
      a.lastSyncMs = QDateTime::currentMSecsSinceEpoch();
      a.lastSummary = QStringLiteral("Error al sincronizar (código %1)").arg(exitCode);
      appendAccountLog(a, QStringLiteral("✗ Error (código %1). Si bisync perdió estado, usa Recuperar (--resync).").arg(exitCode));
      sendNotification(QStringLiteral("OmaGDrive · %1").arg(a.name), a.lastSummary, true);
    }

    saveConfig();
    emit accountsChanged();
  });

  proc->start(QStringLiteral("/usr/bin/flock"), args);
}

void DriveManager::mountAccount(const QString &id) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;
  if (!m_hasRclone || !m_hasFuse3) {
    setBanner(QStringLiteral("Se requiere rclone y fuse3 para montar el disco en la nube."));
    return;
  }

  Account &acc = m_accounts[idx];
  QDir().mkpath(acc.localPath);
  ensureFileManagerBookmark();
  syncSystemdUnitsFor(acc);

  acc.busy = true;
  acc.busyMode = QStringLiteral("mount");
  acc.lastSummary = QStringLiteral("Montando unidad en la nube…");
  appendAccountLog(acc, QStringLiteral("Conectando con Google Drive y montando unidad…"));
  emit accountsChanged();

  const QString unit = QStringLiteral("omagdrive-mount-%1.service").arg(acc.id);
  runSystemctl({QStringLiteral("--user"), QStringLiteral("start"), unit});

  pollMountCompletion(id, 40);
}

void DriveManager::pollMountCompletion(const QString &id, int attemptsLeft) {
  QTimer::singleShot(300, this, [this, id, attemptsLeft]() {
    refreshMountStates();
    const int i = findAccountIndex(id);
    if (i < 0) return;

    if (m_accounts[i].mounted) {
      m_accounts[i].busy = false;
      m_accounts[i].busyMode.clear();
      m_accounts[i].lastStatus = QStringLiteral("ok");
      m_accounts[i].lastSyncMs = QDateTime::currentMSecsSinceEpoch();
      m_accounts[i].lastSummary = QStringLiteral("Montado bajo demanda en %1").arg(m_accounts[i].localPath);
      appendAccountLog(m_accounts[i], QStringLiteral("✓ Unidad montada con caché VFS."));
      sendNotification(QStringLiteral("OmaGDrive · %1").arg(m_accounts[i].name), QStringLiteral("Disco montado correctamente"), false);
      saveConfig();
      emit accountsChanged();
      return;
    }

    if (attemptsLeft > 1) {
      pollMountCompletion(id, attemptsLeft - 1);
      return;
    }

    m_accounts[i].busy = false;
    m_accounts[i].busyMode.clear();
    m_accounts[i].lastStatus = QStringLiteral("error");
    m_accounts[i].lastSummary = QStringLiteral("No se pudo montar la unidad tras 12s. Revisa rclone/fuse3.");
    appendAccountLog(m_accounts[i], QStringLiteral("✗ Falló el montaje de la unidad."));
    saveConfig();
    emit accountsChanged();
  });
}

void DriveManager::unmountAccount(const QString &id) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;

  Account &acc = m_accounts[idx];
  if (!flushAndUnmountSync(acc, 20000)) {
    acc.lastStatus = QStringLiteral("error");
    acc.lastSummary = QStringLiteral("No se pudo desmontar: cierra archivos abiertos primero.");
    appendAccountLog(acc, QStringLiteral("✗ Unidad ocupada, desmontaje cancelado."));
    emit accountsChanged();
    return;
  }

  refreshMountStates();
  acc.lastSummary = QStringLiteral("Cambios subidos y unidad desmontada");
  appendAccountLog(acc, QStringLiteral("✓ Unidad desmontada de forma segura."));
  saveConfig();
  emit accountsChanged();
}

void DriveManager::refreshQuota(const QString &id) {
  const int idx = findAccountIndex(id);
  if (idx < 0 || !m_hasRclone || m_quotaProcs.contains(id)) return;

  const QString remote = m_accounts[idx].remote;
  auto *proc = new QProcess(this);
  m_quotaProcs.insert(id, proc);

  connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          this, [this, id, proc](int exitCode, QProcess::ExitStatus exitStatus) {
    m_quotaProcs.remove(id);
    const QByteArray raw = proc->readAllStandardOutput();
    proc->deleteLater();
    if (exitStatus != QProcess::NormalExit || exitCode != 0) return;

    const int i = findAccountIndex(id);
    if (i < 0) return;
    const QJsonDocument doc = QJsonDocument::fromJson(raw);
    if (!doc.isObject()) return;
    const QJsonObject obj = doc.object();
    if (obj.contains(QStringLiteral("used"))) m_accounts[i].quotaUsed = obj.value(QStringLiteral("used")).toDouble(-1);
    if (obj.contains(QStringLiteral("total"))) m_accounts[i].quotaTotal = obj.value(QStringLiteral("total")).toDouble(-1);
    saveConfig();
    emit accountsChanged();

    // Token is freshly validated/refreshed by rclone about; resolve user email if missing
    if (m_accounts[i].email.isEmpty()) {
      fetchDriveUserEmail(m_accounts[i].remote, id);
    }
  });

  proc->start(QStringLiteral("/usr/bin/rclone"), {QStringLiteral("about"), remote, QStringLiteral("--json")});
}

bool DriveManager::isPathMounted(const QString &path) const {
  QFile f(QStringLiteral("/proc/mounts"));
  if (!f.open(QIODevice::ReadOnly)) return false;
  const QString content = QString::fromUtf8(f.readAll());
  const QString target = QDir::cleanPath(path);
  for (const QString &line : content.split('\n', Qt::SkipEmptyParts)) {
    const QStringList parts = line.split(' ');
    if (parts.size() < 2) continue;
    QString mountPoint = parts[1];
    mountPoint.replace(QStringLiteral("\\040"), QStringLiteral(" "));
    if (QDir::cleanPath(mountPoint) == target) return true;
  }
  return false;
}

void DriveManager::refreshMountStates() {
  bool changed = false;
  bool shouldSave = false;
  for (auto &acc : m_accounts) {
    const bool m = isPathMounted(acc.localPath);
    if (acc.mounted != m) {
      acc.mounted = m;
      changed = true;
    }
    if (m && acc.mode == QStringLiteral("mount") && acc.lastStatus != QStringLiteral("ok") && !acc.busy) {
      acc.lastStatus = QStringLiteral("ok");
      if (acc.lastSyncMs <= 0) acc.lastSyncMs = QDateTime::currentMSecsSinceEpoch();
      acc.lastSummary = QStringLiteral("Montado bajo demanda en %1").arg(acc.localPath);
      changed = true;
      shouldSave = true;
    }
  }
  if (shouldSave) saveConfig();
  if (changed) emit accountsChanged();
}

void DriveManager::ensureFileManagerBookmark() const {
  const QString uri = QStringLiteral("file://") + QDir::cleanPath(m_rootDir);

  // If the native Folio plugin (~/.local/share/folio/plugins/omagdrive) is installed,
  // remove any plain bookmark from bookmarks.json so OmaGDrive appears once with its custom icon.
  const QString folioPluginDir = QDir::homePath() + QStringLiteral("/.local/share/folio/plugins/omagdrive");
  const QString folioPath = QDir::homePath() + QStringLiteral("/.config/folio/bookmarks.json");
  if (QFileInfo::exists(folioPluginDir) && QFileInfo::exists(folioPath)) {
    QFile f(folioPath);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
      const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
      f.close();
      if (doc.isArray()) {
        QJsonArray next;
        for (const QJsonValue &v : doc.array()) {
          if (v.toObject().value(QStringLiteral("uri")).toString() != uri) next.append(v);
        }
        QSaveFile out(folioPath);
        if (out.open(QIODevice::WriteOnly | QIODevice::Text)) {
          out.write(QJsonDocument(next).toJson(QJsonDocument::Indented));
          out.commit();
        }
      }
    }
  }

  const QString gtkPath = QDir::homePath() + QStringLiteral("/.config/gtk-3.0/bookmarks");
  const QString gtkLine = uri + QStringLiteral(" OmaGDrive");
  QString content;
  QFile gf(gtkPath);
  if (gf.open(QIODevice::ReadOnly | QIODevice::Text)) {
    content = QString::fromUtf8(gf.readAll());
    gf.close();
  }
  if (!content.contains(uri)) {
    QDir().mkpath(QFileInfo(gtkPath).absolutePath());
    QSaveFile out(gtkPath);
    if (out.open(QIODevice::WriteOnly | QIODevice::Text)) {
      if (!content.isEmpty() && !content.endsWith('\n')) content += '\n';
      content += gtkLine + '\n';
      out.write(content.toUtf8());
      out.commit();
    }
  }
}

void DriveManager::removeFileManagerBookmark() const {
  const QString uri = QStringLiteral("file://") + QDir::cleanPath(m_rootDir);

  const QString folioPath = QDir::homePath() + QStringLiteral("/.config/folio/bookmarks.json");
  if (QFileInfo::exists(folioPath)) {
    QFile f(folioPath);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
      const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
      f.close();
      if (doc.isArray()) {
        QJsonArray next;
        for (const QJsonValue &v : doc.array()) {
          if (v.toObject().value(QStringLiteral("uri")).toString() != uri) next.append(v);
        }
        QSaveFile out(folioPath);
        if (out.open(QIODevice::WriteOnly | QIODevice::Text)) {
          out.write(QJsonDocument(next).toJson(QJsonDocument::Indented));
          out.commit();
        }
      }
    }
  }

  const QString gtkPath = QDir::homePath() + QStringLiteral("/.config/gtk-3.0/bookmarks");
  if (QFileInfo::exists(gtkPath)) {
    QFile gf(gtkPath);
    if (gf.open(QIODevice::ReadOnly | QIODevice::Text)) {
      const QStringList lines = QString::fromUtf8(gf.readAll()).split('\n');
      gf.close();
      QStringList kept;
      for (const QString &l : lines) {
        if (!l.startsWith(uri)) kept.append(l);
      }
      QSaveFile out(gtkPath);
      if (out.open(QIODevice::WriteOnly | QIODevice::Text)) {
        out.write(kept.join('\n').toUtf8());
        out.commit();
      }
    }
  }
}

void DriveManager::openAccountFolder(const QString &id) {
  const int idx = findAccountIndex(id);
  if (idx < 0) return;
  if (!QFileInfo::exists(m_accounts[idx].localPath)) {
    scanFolderIntegrity();
    return;
  }
  QProcess::startDetached(QStringLiteral("xdg-open"), {m_accounts[idx].localPath});
}

void DriveManager::openRootFolder() {
  QDir().mkpath(m_rootDir);
  QProcess::startDetached(QStringLiteral("xdg-open"), {m_rootDir});
}

void DriveManager::resetAccountProgress(Account &acc) {
  acc.progressPercent = -1;
  acc.progressTransferred.clear();
  acc.progressSpeed.clear();
  acc.progressEta.clear();
  acc.progressFile.clear();
}

void DriveManager::parseRcloneProgressLine(Account &acc, const QString &line) {
  QString clean = line.trimmed();
  if (clean.isEmpty()) return;
  static const QRegularExpression prefixRe(QStringLiteral(R"(^\d{4}/\d{2}/\d{2}\s+\d{2}:\d{2}:\d{2}\s+(INFO|NOTICE|ERROR)\s*:\s*)"));
  clean.remove(prefixRe);
  clean = clean.trimmed();
  if (clean.isEmpty()) return;

  static const QRegularExpression statsRe(
    QStringLiteral(R"(^([0-9.]+\s*[A-Za-z]+)\s*/\s*([0-9.]+\s*[A-Za-z]+),\s*(\d+)%(?:,\s*([^,]+))?(?:,\s*ETA\s*(.+))?$)")
  );
  const auto m = statsRe.match(clean);
  if (m.hasMatch()) {
    acc.progressTransferred = m.captured(1).trimmed() + QStringLiteral(" / ") + m.captured(2).trimmed();
    acc.progressPercent = qBound(0, m.captured(3).toInt(), 100);
    acc.progressSpeed = m.captured(4).trimmed();
    const QString eta = m.captured(5).trimmed();
    acc.progressEta = (eta.isEmpty() || eta == QStringLiteral("-")) ? QString() : (QStringLiteral("ETA ") + eta);
    return;
  }

  static const QRegularExpression fileRe(QStringLiteral(R"(^(.+?):\s+(Copied|Updated|Deleted|Moved)\b)"));
  const auto fm = fileRe.match(clean);
  if (fm.hasMatch()) {
    acc.progressFile = fm.captured(1).trimmed();
  }

  appendAccountLog(acc, clean);
}

void DriveManager::appendAccountLog(Account &acc, const QString &line) {
  QString clean = line.trimmed();
  if (clean.isEmpty()) return;
  static const QRegularExpression prefixRe(QStringLiteral(R"(^\d{4}/\d{2}/\d{2}\s+\d{2}:\d{2}:\d{2}\s+(INFO|NOTICE|ERROR)\s*:\s*)"));
  clean.remove(prefixRe);
  acc.logLines.append(clean);
  while (acc.logLines.size() > 14) acc.logLines.removeFirst();
}

void DriveManager::runSystemctl(const QStringList &args) const {
  const QString bin = QStandardPaths::findExecutable(QStringLiteral("systemctl"));
  if (bin.isEmpty()) return;
  QProcess::execute(bin, args);
}

void DriveManager::syncSystemdUnitsFor(const Account &acc) {
  QDir().mkpath(systemdUserDir());

  const QString bisyncSvc = QStringLiteral("omagdrive-bisync-%1.service").arg(acc.id);
  const QString bisyncTimer = QStringLiteral("omagdrive-bisync-%1.timer").arg(acc.id);
  const QString mountSvc = QStringLiteral("omagdrive-mount-%1.service").arg(acc.id);

  if (acc.mode == QStringLiteral("bisync")) {
    runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), mountSvc});
    QFile::remove(systemdUserDir() + QStringLiteral("/") + mountSvc);

    QString binPath = QCoreApplication::applicationFilePath();
    if (!QFileInfo(binPath).isExecutable() || binPath.contains(QStringLiteral("/build/"))) {
      const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin/omagdrive");
      const QString pathBin = QStandardPaths::findExecutable(QStringLiteral("omagdrive"));
      if (QFileInfo(localBin).isExecutable()) binPath = localBin;
      else if (!pathBin.isEmpty()) binPath = pathBin;
    }

    QFile sf(systemdUserDir() + QStringLiteral("/") + bisyncSvc);
    if (sf.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
      QTextStream out(&sf);
      out << "[Unit]\n"
          << "Description=OmaGDrive Bisync (" << acc.name << ")\n"
          << "After=network-online.target\n\n"
          << "[Service]\n"
          << "Type=oneshot\n"
          << "ExecStart=\"" << binPath << "\" --sync \"" << acc.id << "\"\n";
    }

    const int mins = qBound(5, acc.intervalMinutes, 1440);
    QFile tf(systemdUserDir() + QStringLiteral("/") + bisyncTimer);
    if (tf.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
      QTextStream out(&tf);
      out << "[Unit]\n"
          << "Description=OmaGDrive Bisync Timer (" << acc.name << ")\n\n"
          << "[Timer]\n"
          << "OnStartupSec=1min\n"
          << "OnUnitInactiveSec=" << mins << "min\n"
          << "AccuracySec=15s\n\n"
          << "[Install]\n"
          << "WantedBy=timers.target\n";
    }

    runSystemctl({QStringLiteral("--user"), QStringLiteral("daemon-reload")});
    if (acc.autoEnabled) {
      runSystemctl({QStringLiteral("--user"), QStringLiteral("enable"), QStringLiteral("--now"), bisyncTimer});
    } else {
      runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), bisyncTimer});
    }
  } else {
    runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), bisyncTimer});
    QFile::remove(systemdUserDir() + QStringLiteral("/") + bisyncSvc);
    QFile::remove(systemdUserDir() + QStringLiteral("/") + bisyncTimer);

    QFile mf(systemdUserDir() + QStringLiteral("/") + mountSvc);
    if (mf.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
      QTextStream out(&mf);
      out << "[Unit]\n"
          << "Description=OmaGDrive Cloud Mount (" << acc.name << ")\n"
          << "After=network-online.target\n\n"
          << "[Service]\n"
          << "Type=simple\n"
          << "ExecStartPre=/usr/bin/mkdir -p \"" << acc.localPath << "\"\n"
          << "ExecStart=/usr/bin/rclone mount \"" << acc.remote << "\" \"" << acc.localPath
          << "\" --vfs-cache-mode full --vfs-cache-max-age 24h --vfs-read-chunk-size 32M --dir-cache-time 5m\n"
          << "ExecStop=/usr/bin/fusermount3 -u \"" << acc.localPath << "\"\n"
          << "TimeoutStopSec=30\n"
          << "Restart=on-failure\n"
          << "RestartSec=5\n\n"
          << "[Install]\n"
          << "WantedBy=default.target\n";
    }

    runSystemctl({QStringLiteral("--user"), QStringLiteral("daemon-reload")});
    if (acc.autoEnabled) {
      runSystemctl({QStringLiteral("--user"), QStringLiteral("enable"), mountSvc});
    } else {
      runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), mountSvc});
    }
  }
}

void DriveManager::removeSystemdUnitsFor(const QString &id) {
  const QString bisyncSvc = QStringLiteral("omagdrive-bisync-%1.service").arg(id);
  const QString bisyncTimer = QStringLiteral("omagdrive-bisync-%1.timer").arg(id);
  const QString mountSvc = QStringLiteral("omagdrive-mount-%1.service").arg(id);

  runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), bisyncTimer});
  runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), mountSvc});
  QFile::remove(systemdUserDir() + QStringLiteral("/") + bisyncSvc);
  QFile::remove(systemdUserDir() + QStringLiteral("/") + bisyncTimer);
  QFile::remove(systemdUserDir() + QStringLiteral("/") + mountSvc);
  runSystemctl({QStringLiteral("--user"), QStringLiteral("daemon-reload")});
}

int DriveManager::runCliSchedule(const QString &id, const QString &spec) {
  QTextStream out(stdout);
  const int idx = findAccountIndex(id);
  if (idx < 0) {
    out << "Cuenta no encontrada: " << id << "\n";
    return 1;
  }

  const QString clean = spec.trimmed().toLower();
  if (clean == QStringLiteral("manual") || clean == QStringLiteral("off") || clean == QStringLiteral("false")) {
    updateAccountSchedule(id, false, m_accounts[idx].intervalMinutes);
    out << "manual\n";
    return 0;
  }

  bool ok = false;
  const int mins = clean.toInt(&ok);
  if (!ok || mins < 5 || mins > 1440) {
    out << "Intervalo inválido (usa 'manual' o un número entre 5 y 1440 minutos)\n";
    return 1;
  }

  updateAccountSchedule(id, true, mins);
  out << mins << "\n";
  return 0;
}

int DriveManager::runCliSync(const QString &id, const QString &mode, bool notifyOnSuccess) {
  const int idx = findAccountIndex(id);
  if (idx < 0) {
    QTextStream(stderr) << "OmaGDrive: cuenta no encontrada: " << id << "\n";
    return 2;
  }

  Account &acc = m_accounts[idx];
  if (!verifyBisyncFolderPresent(acc)) {
    acc.lastStatus = QStringLiteral("error");
    acc.lastSummary = acc.detectedRenamedName.isEmpty()
                          ? QStringLiteral("Carpeta local no encontrada. Sincronización detenida por seguridad.")
                          : QStringLiteral("Carpeta renombrada a '%1'. Abre OmaGDrive para adoptar el nuevo nombre.").arg(acc.detectedRenamedName);
    saveConfig();
    sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name), acc.lastSummary, true);
    QTextStream(stderr) << acc.lastSummary << "\n";
    return 98;
  }

  QString output;
  const int code = runBisyncBlocking(acc, mode, &output);
  if (!output.isEmpty()) {
    QTextStream(stdout) << output;
    if (!output.endsWith('\n')) QTextStream(stdout) << "\n";
  }

  if (code == 0) {
    if (mode != QStringLiteral("dry-run")) {
      acc.lastStatus = QStringLiteral("ok");
      acc.lastSyncMs = QDateTime::currentMSecsSinceEpoch();
      acc.lastSummary = (mode == QStringLiteral("resync"))
                            ? QStringLiteral("Recuperación (--resync) completada")
                            : QStringLiteral("Sincronizado correctamente");
      saveConfig();
    }
    if (notifyOnSuccess) {
      sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name),
                       mode == QStringLiteral("dry-run")
                           ? QStringLiteral("Simulación completada sin modificar archivos")
                           : acc.lastSummary,
                       false);
    }
  } else if (code == 99) {
    if (notifyOnSuccess) {
      sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name),
                       QStringLiteral("Ya hay una sincronización en curso"), false);
    }
  } else {
    acc.lastStatus = QStringLiteral("error");
    acc.lastSyncMs = QDateTime::currentMSecsSinceEpoch();
    acc.lastSummary = QStringLiteral("Error al sincronizar (código %1)").arg(code);
    saveConfig();
    sendNotification(QStringLiteral("OmaGDrive · %1").arg(acc.name), acc.lastSummary, true);
  }

  return code;
}

int DriveManager::runCliUninstall(bool force) {
  QTextStream out(stdout);
  out << "=== Desinstalación segura de OmaGDrive ===\n";

  for (const auto &acc : m_accounts) {
    out << "\n-> Asegurando cuenta '" << acc.name << "' (" << acc.mode << ")...\n";
    out.flush();

    if (acc.mode == QStringLiteral("mount")) {
      QStringList stillOpen;
      if (!closeProcessesGracefully(acc.localPath, &stillOpen)) {
        out << "   ✗ Hay archivos abiertos en " << acc.localPath << " (" << stillOpen.join(QStringLiteral(", ")) << ").\n";
        if (!force) {
          out << "   Desinstalación detenida para evitar pérdida de datos. Cierra esos programas o usa --force.\n";
          return 1;
        }
      }
      if (isPathMounted(acc.localPath)) {
        out << "   Subiendo caché VFS pendiente y desmontando unidad...\n";
        out.flush();
        if (!flushAndUnmountSync(acc, 25000)) {
          out << "   ✗ No se pudo desmontar " << acc.localPath << ".\n";
          if (!force) {
            out << "   Desinstalación detenida para proteger tus archivos.\n";
            return 1;
          }
        }
      }
      out << "   ✓ Cambios subidos y unidad desmontada.\n";
    } else {
      out << "   Ejecutando sincronización final hacia Google Drive (" << acc.remote << ")...\n";
      out.flush();
      QString syncOut;
      const int code = runBisyncBlocking(acc, QStringLiteral("bisync"), &syncOut);
      if (code != 0) {
        out << "   ✗ La sincronización final falló (código " << code << ").\n";
        if (!force) {
          out << "   Desinstalación detenida para no dejar cambios locales sin respaldar en Drive.\n";
          out << "   Soluciona el error o vuelve a ejecutar con: omagdrive --uninstall --force\n";
          return 1;
        }
      } else {
        out << "   ✓ Última sincronización completada con éxito.\n";
      }
    }

    removeSystemdUnitsFor(acc.id);
  }

  QDir sdDir(systemdUserDir());
  const QStringList leftoverUnits = sdDir.entryList({QStringLiteral("omagdrive-*")}, QDir::Files);
  for (const QString &u : leftoverUnits) {
    runSystemctl({QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), u});
    sdDir.remove(u);
  }
  runSystemctl({QStringLiteral("--user"), QStringLiteral("daemon-reload")});

  const QString home = QDir::homePath();
  const QStringList filesToRemove = {
    home + QStringLiteral("/.local/bin/omagdrive"),
    home + QStringLiteral("/.local/share/applications/omagdrive.desktop"),
    home + QStringLiteral("/.local/share/icons/hicolor/scalable/apps/omagdrive.svg"),
    home + QStringLiteral("/.local/share/icons/hicolor/256x256/apps/omagdrive.png")
  };
  for (const QString &f : filesToRemove) {
    if (QFileInfo::exists(f)) {
      QFile::remove(f);
      out << "✓ Eliminado: " << f << "\n";
    }
  }

  QDir(home + QStringLiteral("/.config/omagdrive")).removeRecursively();
  out << "✓ Eliminada configuración: ~/.config/omagdrive\n";
  removeFileManagerBookmark();

  const QString pluginDir = home + QStringLiteral("/.config/omarchy/plugins/dandiaz2210.omagdrive");
  QString omarchyBin = QStandardPaths::findExecutable(QStringLiteral("omarchy"));
  if (omarchyBin.isEmpty() && QFileInfo::exists(QStringLiteral("/usr/share/omarchy/bin/omarchy"))) {
    omarchyBin = QStringLiteral("/usr/share/omarchy/bin/omarchy");
  } else if (omarchyBin.isEmpty() && QFileInfo::exists(home + QStringLiteral("/.local/share/omarchy/bin/omarchy"))) {
    omarchyBin = home + QStringLiteral("/.local/share/omarchy/bin/omarchy");
  }
  if (!omarchyBin.isEmpty()) {
    QProcess disableProc;
    disableProc.start(omarchyBin, {QStringLiteral("plugin"), QStringLiteral("disable"), QStringLiteral("dandiaz2210.omagdrive")});
    disableProc.waitForFinished(5000);
  }
  if (QFileInfo::exists(pluginDir)) {
    QDir(pluginDir).removeRecursively();
    out << "✓ Eliminado plugin de barra: " << pluginDir << "\n";
  }

  const QString sharedDir = home + QStringLiteral("/.local/share/omagdrive");
  if (QFileInfo::exists(sharedDir)) {
    QDir(sharedDir).removeRecursively();
    out << "✓ Eliminados recursos compartidos: " << sharedDir << "\n";
  }

  const QString folioPluginDir = home + QStringLiteral("/.local/share/folio/plugins/omagdrive");
  if (QFileInfo::exists(folioPluginDir)) {
    QDir(folioPluginDir).removeRecursively();
    out << "✓ Eliminado plugin de Folio: " << folioPluginDir << "\n";
  }

  out << "\n✓ OmaGDrive desinstalado de forma segura.\n";
  out << "  Tus carpetas locales (~/OmaGDrive) y tus remotos de rclone se conservaron intactos.\n";
  return 0;
}

void DriveManager::ensureBarPluginInstalled() const {
  const QString home = QDir::homePath();
  const QString omarchyCfgDir = home + QStringLiteral("/.config/omarchy");
  if (!QFileInfo::exists(omarchyCfgDir)) return;

  const QString appDir = QCoreApplication::applicationDirPath();
  const QStringList candidates = {
    QDir::cleanPath(appDir + QStringLiteral("/../share/omagdrive/bar-plugin")),
    QStringLiteral("/usr/share/omagdrive/bar-plugin"),
    QDir::cleanPath(appDir + QStringLiteral("/../bar-plugin"))
  };

  QString srcDir;
  for (const QString &cand : candidates) {
    if (QFileInfo::exists(cand + QStringLiteral("/manifest.json"))
        && QFileInfo::exists(cand + QStringLiteral("/Panel.qml"))) {
      srcDir = cand;
      break;
    }
  }
  if (srcDir.isEmpty()) return;

  const QString dstDir = omarchyCfgDir + QStringLiteral("/plugins/dandiaz2210.omagdrive");
  const QString enabledMarker = home + QStringLiteral("/.config/omagdrive/.bar-plugin-enabled");
  const bool firstInstall = !QFileInfo::exists(dstDir + QStringLiteral("/manifest.json"));
  QDir().mkpath(dstDir);

  const QStringList files = {QStringLiteral("manifest.json"), QStringLiteral("Panel.qml")};
  for (const QString &fname : files) {
    QFile in(srcDir + QStringLiteral("/") + fname);
    if (!in.open(QIODevice::ReadOnly)) continue;
    const QByteArray newBytes = in.readAll();

    const QString dstFile = dstDir + QStringLiteral("/") + fname;
    QFile cur(dstFile);
    if (cur.open(QIODevice::ReadOnly) && cur.readAll() == newBytes) {
      continue;
    }
    QSaveFile out(dstFile);
    if (out.open(QIODevice::WriteOnly)) {
      out.write(newBytes);
      out.commit();
    }
  }

  bool alreadyInShell = false;
  QFile shellFile(omarchyCfgDir + QStringLiteral("/shell.json"));
  if (shellFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
    alreadyInShell = QString::fromUtf8(shellFile.readAll()).contains(QStringLiteral("dandiaz2210.omagdrive"));
  }

  if (alreadyInShell && !QFileInfo::exists(enabledMarker)) {
    QDir().mkpath(QFileInfo(enabledMarker).absolutePath());
    QSaveFile mf(enabledMarker);
    if (mf.open(QIODevice::WriteOnly)) {
      mf.write("1\n");
      mf.commit();
    }
  }

  if ((firstInstall || !QFileInfo::exists(enabledMarker)) && !alreadyInShell) {
    QString omarchyRoot = qEnvironmentVariable("OMARCHY_PATH");
    if (omarchyRoot.isEmpty()) {
      if (QFileInfo::exists(QStringLiteral("/usr/share/omarchy/bin/omarchy"))) {
        omarchyRoot = QStringLiteral("/usr/share/omarchy");
      } else if (QFileInfo::exists(home + QStringLiteral("/.local/share/omarchy/bin/omarchy"))) {
        omarchyRoot = home + QStringLiteral("/.local/share/omarchy");
      }
    }

    QString omarchyBin = QStandardPaths::findExecutable(QStringLiteral("omarchy"));
    if (omarchyBin.isEmpty() && !omarchyRoot.isEmpty()) {
      omarchyBin = omarchyRoot + QStringLiteral("/bin/omarchy");
    }
    QString omarchyShellBin = QStandardPaths::findExecutable(QStringLiteral("omarchy-shell"));
    if (omarchyShellBin.isEmpty() && !omarchyRoot.isEmpty()
        && QFileInfo::exists(omarchyRoot + QStringLiteral("/bin/omarchy-shell"))) {
      omarchyShellBin = omarchyRoot + QStringLiteral("/bin/omarchy-shell");
    }

    if (!omarchyBin.isEmpty() && QFileInfo::exists(omarchyBin)) {
      QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
      if (!omarchyRoot.isEmpty()) {
        env.insert(QStringLiteral("OMARCHY_PATH"), omarchyRoot);
        const QString omarchyBinDir = omarchyRoot + QStringLiteral("/bin");
        const QString curPath = env.value(QStringLiteral("PATH"));
        if (!curPath.contains(omarchyBinDir)) {
          env.insert(QStringLiteral("PATH"), omarchyBinDir + QStringLiteral(":") + curPath);
        }
      }

      // Force Omarchy shell to discover the newly written plugin folder before enabling it
      if (!omarchyShellBin.isEmpty()) {
        QProcess rescan;
        rescan.setProcessEnvironment(env);
        rescan.start(omarchyShellBin, {QStringLiteral("shell"), QStringLiteral("rescanPlugins")});
        rescan.waitForFinished(4000);
        QThread::msleep(150);
      }

      auto tryEnable = [&](const QStringList &args) -> bool {
        QProcess p;
        p.setProcessEnvironment(env);
        p.start(omarchyBin, args);
        return p.waitForFinished(5000) && p.exitCode() == 0;
      };

      bool enabledOk = tryEnable({
        QStringLiteral("plugin"), QStringLiteral("enable"),
        QStringLiteral("dandiaz2210.omagdrive"),
        QStringLiteral("--after"), QStringLiteral("omarchy.tray")
      });
      if (!enabledOk) {
        QThread::msleep(300);
        enabledOk = tryEnable({
          QStringLiteral("plugin"), QStringLiteral("enable"),
          QStringLiteral("dandiaz2210.omagdrive"),
          QStringLiteral("--section"), QStringLiteral("right")
        });
      }
      if (enabledOk) {
        QDir().mkpath(QFileInfo(enabledMarker).absolutePath());
        QSaveFile mf(enabledMarker);
        if (mf.open(QIODevice::WriteOnly)) {
          mf.write("1\n");
          mf.commit();
        }
      }
    }
  }
}

void DriveManager::loadConfig() {
  QFile file(configPath());
  if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) return;

  const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
  if (!doc.isObject()) return;
  const QJsonArray arr = doc.object().value(QStringLiteral("accounts")).toArray();

  m_accounts.clear();
  for (const QJsonValue &val : arr) {
    if (!val.isObject()) continue;
    const QJsonObject o = val.toObject();
    Account acc;
    acc.id = o.value(QStringLiteral("id")).toString();
    acc.name = o.value(QStringLiteral("name")).toString();
    acc.email = o.value(QStringLiteral("email")).toString();
    acc.remote = o.value(QStringLiteral("remote")).toString();
    acc.localPath = o.value(QStringLiteral("localPath")).toString();
    acc.mode = o.value(QStringLiteral("mode")).toString(QStringLiteral("bisync"));
    acc.intervalMinutes = qBound(5, o.value(QStringLiteral("intervalMinutes")).toInt(5), 1440);
    acc.autoEnabled = o.value(QStringLiteral("autoEnabled")).toBool(true);
    acc.lastStatus = o.value(QStringLiteral("lastStatus")).toString(QStringLiteral("idle"));
    acc.lastSyncMs = static_cast<qint64>(o.value(QStringLiteral("lastSyncMs")).toDouble(0));
    acc.lastSummary = o.value(QStringLiteral("lastSummary")).toString(QStringLiteral("Listo"));
    acc.quotaUsed = o.value(QStringLiteral("quotaUsed")).toDouble(-1);
    acc.quotaTotal = o.value(QStringLiteral("quotaTotal")).toDouble(-1);

    acc.excludes.clear();
    for (const QJsonValue &ev : o.value(QStringLiteral("excludes")).toArray()) {
      const QString s = ev.toString().trimmed();
      if (!s.isEmpty()) acc.excludes.append(s);
    }
    if (!acc.id.isEmpty() && !acc.remote.isEmpty()) {
      m_accounts.append(acc);
    }
  }
}

void DriveManager::saveConfig() const {
  QDir().mkpath(QFileInfo(configPath()).absolutePath());

  QJsonArray arr;
  for (const auto &acc : m_accounts) {
    QJsonObject o;
    o.insert(QStringLiteral("id"), acc.id);
    o.insert(QStringLiteral("name"), acc.name);
    o.insert(QStringLiteral("email"), acc.email);
    o.insert(QStringLiteral("remote"), acc.remote);
    o.insert(QStringLiteral("localPath"), acc.localPath);
    o.insert(QStringLiteral("mode"), acc.mode);
    o.insert(QStringLiteral("intervalMinutes"), acc.intervalMinutes);
    o.insert(QStringLiteral("autoEnabled"), acc.autoEnabled);
    o.insert(QStringLiteral("lastStatus"), acc.lastStatus);
    o.insert(QStringLiteral("lastSyncMs"), static_cast<double>(acc.lastSyncMs));
    o.insert(QStringLiteral("lastSummary"), acc.lastSummary);
    o.insert(QStringLiteral("quotaUsed"), acc.quotaUsed);
    o.insert(QStringLiteral("quotaTotal"), acc.quotaTotal);
    QJsonArray exArr;
    for (const QString &ex : acc.excludes) exArr.append(ex);
    o.insert(QStringLiteral("excludes"), exArr);
    arr.append(o);
  }

  QJsonObject root;
  root.insert(QStringLiteral("version"), 1);
  root.insert(QStringLiteral("rootDir"), m_rootDir);
  root.insert(QStringLiteral("accounts"), arr);

  QSaveFile out(configPath());
  if (out.open(QIODevice::WriteOnly | QIODevice::Text)) {
    out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    out.commit();
  }
}

QString DriveManager::formatBytes(double bytes) const {
  if (bytes < 0) return QStringLiteral("—");
  const char *units[] = {"B", "KB", "MB", "GB", "TB", "PB"};
  int idx = 0;
  while (bytes >= 1024.0 && idx < 5) {
    bytes /= 1024.0;
    ++idx;
  }
  const int dec = idx >= 3 ? 1 : 0;
  return QStringLiteral("%1 %2").arg(QString::number(bytes, 'f', dec), QLatin1String(units[idx]));
}

QString DriveManager::formatRelativeTime(double timestampMs) const {
  if (timestampMs <= 0) return QStringLiteral("Sin registro");
  const QDateTime dt = QDateTime::fromMSecsSinceEpoch(static_cast<qint64>(timestampMs));
  const QDateTime nowDt = QDateTime::currentDateTime();
  const qint64 diffSec = qMax<qint64>(0, dt.secsTo(nowDt));
  const QString exactTime = dt.toString(QStringLiteral("HH:mm"));
  if (diffSec < 60) return QStringLiteral("%1 (hace unos segundos)").arg(exactTime);
  const qint64 diffMin = diffSec / 60;
  if (diffMin < 60) return QStringLiteral("%1 (hace %2 min)").arg(exactTime).arg(diffMin);
  const qint64 diffHr = diffMin / 60;
  if (dt.date() == nowDt.date()) return QStringLiteral("%1 (hace %2 h)").arg(exactTime).arg(diffHr);
  return dt.toString(QStringLiteral("dd/MM HH:mm"));
}
