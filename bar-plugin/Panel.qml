import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var bar
  property string moduleName
  property var settings

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color barFg: bar && bar.barForeground ? bar.barForeground : fg
  readonly property color fgMuted: Qt.rgba(fg.r, fg.g, fg.b, 0.72)
  readonly property color fgSubtle: Qt.rgba(fg.r, fg.g, fg.b, 0.54)
  readonly property color urgentColor: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontName: bar ? bar.fontFamily : Style.font.family

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string configPath: homeDir + "/.config/omagdrive/accounts.json"

  property var accounts: []
  property string selectedId: ""
  property bool popupOpen: false
  property bool localSyncing: false
  property bool externalSyncing: false
  readonly property bool syncing: localSyncing || externalSyncing
  property string syncMode: "bisync" // "bisync" | "dry-run" | "resync"
  property string syncingName: ""
  property bool recentSuccess: false
  property bool resyncConfirmArmed: false
  property bool autoTimerEnabled: false
  property bool selectedMounted: false
  property var logLines: []
  property string liveSummary: ""
  property double liveQuotaUsed: -1
  property double liveQuotaTotal: -1
  property int clockTick: 0
  property bool showCustomSchedule: false
  property string customHoursText: "0"
  property string customMinutesText: "10"

  readonly property int currentIntervalMins: currentAccount ? Math.max(5, Number(currentAccount.intervalMinutes || 5)) : 5
  readonly property bool currentAutoEnabled: currentAccount ? Boolean(currentAccount.autoEnabled) : false
  readonly property bool currentHasCustomInterval: currentAutoEnabled
    && currentIntervalMins !== 5
    && currentIntervalMins !== 15
    && currentIntervalMins !== 30
    && currentIntervalMins !== 60

  readonly property var currentAccount: {
    if (!accounts || accounts.length === 0) return null
    for (var i = 0; i < accounts.length; i++) {
      if (accounts[i].id === selectedId) return accounts[i]
    }
    return accounts[0]
  }

  readonly property string effectiveStatus: currentAccount ? String(currentAccount.lastStatus || "idle") : "idle"
  readonly property double effectiveLastSyncMs: currentAccount ? Number(currentAccount.lastSyncMs || 0) : 0
  readonly property double effectiveQuotaUsed: liveQuotaUsed >= 0 ? liveQuotaUsed : (currentAccount ? Number(currentAccount.quotaUsed || -1) : -1)
  readonly property double effectiveQuotaTotal: liveQuotaTotal > 0 ? liveQuotaTotal : (currentAccount ? Number(currentAccount.quotaTotal || -1) : -1)
  readonly property bool hasQuota: effectiveQuotaUsed >= 0 && effectiveQuotaTotal > 0
  readonly property real quotaRatio: hasQuota ? Math.max(0, Math.min(1, effectiveQuotaUsed / effectiveQuotaTotal)) : 0
  readonly property bool hasAnyError: {
    for (var i = 0; i < accounts.length; i++) {
      if (accounts[i].lastStatus === "error") return true
    }
    return false
  }

  readonly property string lastSyncLabel: {
    var _ = clockTick
    if (effectiveLastSyncMs <= 0) return "Sin registro"
    var d = new Date(effectiveLastSyncMs)
    var now = new Date()
    var hh = (d.getHours() < 10 ? "0" : "") + d.getHours()
    var mm = (d.getMinutes() < 10 ? "0" : "") + d.getMinutes()
    var exact = hh + ":" + mm
    var diffSec = Math.max(0, Math.floor((now.getTime() - effectiveLastSyncMs) / 1000))
    if (diffSec < 60) return exact + " (hace unos segundos)"
    var diffMin = Math.floor(diffSec / 60)
    if (diffMin < 60) return exact + " (hace " + diffMin + " min)"
    var diffHr = Math.floor(diffMin / 60)
    if (d.getDate() === now.getDate() && d.getMonth() === now.getMonth() && d.getFullYear() === now.getFullYear()) {
      return exact + " (hace " + diffHr + " h)"
    }
    return d.getDate() + "/" + (d.getMonth() + 1) + " " + exact
  }

  readonly property string statusLine: {
    if (syncing) {
      if (syncMode === "dry-run") return "Simulando sincronización…"
      if (syncMode === "resync") return "Ejecutando recuperación (--resync)…"
      return "Sincronizando" + (syncingName !== "" ? (" " + syncingName) : "") + "…"
    }
    if (!currentAccount) return "Sin cuentas configuradas"
    if (currentAccount.mode === "mount") {
      return (selectedMounted ? "Montado bajo demanda" : "Desmontado") + (effectiveLastSyncMs > 0 ? (" · " + lastSyncLabel) : "")
    }
    if (effectiveStatus === "error") return "Error · " + lastSyncLabel
    if (effectiveStatus === "ok") return "Sincronizado · " + lastSyncLabel
    return "Listo"
  }

  readonly property bool tooltipHovered: visible && opacity > 0 && !popupOpen && barMouse.containsMouse
  readonly property string tooltipText: {
    if (accounts.length === 0) return "OmaGDrive · Sin cuentas\nClic para abrir OmaGDrive"
    return "OmaGDrive · " + statusLine
      + "\nClic izq: Panel · Clic der: Sincronizar · Clic medio: Abrir app"
  }

  implicitWidth: 26
  implicitHeight: bar ? bar.barSize : 26

  function close() {
    popupOpen = false
  }

  function formatIntervalLabel(mins) {
    var mTotal = Math.max(5, Number(mins || 5))
    var h = Math.floor(mTotal / 60)
    var m = mTotal % 60
    if (h > 0 && m > 0) return h + "h " + m + "m"
    if (h > 0) return h + "h"
    return m + "m"
  }

  function parsedCustomMinutes() {
    var h = customHoursText.trim() === "" ? 0 : parseInt(customHoursText, 10)
    var m = customMinutesText.trim() === "" ? 0 : parseInt(customMinutesText, 10)
    if (isNaN(h) || isNaN(m) || h < 0 || m < 0 || h > 24 || m > 59) return -1
    return h * 60 + m
  }

  function applySchedule(autoEnabled, mins) {
    if (!currentAccount || scheduleProc.running) return
    var acc = currentAccount
    var spec = autoEnabled ? String(Math.max(5, Math.min(1440, Number(mins || 5)))) : "manual"
    autoTimerEnabled = autoEnabled
    showCustomSchedule = false
    scheduleProc.pendingLabel = autoEnabled
      ? ("Frecuencia actualizada: cada " + formatIntervalLabel(Number(spec)))
      : "Frecuencia cambiada a Manual"
    scheduleProc.command = [
      "bash", "-c",
      "omagdrive --schedule " + shellSingleQuote(acc.id) + " " + shellSingleQuote(spec) + " 2>&1"
    ]
    scheduleProc.running = true
  }

  function applyCustomSchedule() {
    var total = parsedCustomMinutes()
    if (total >= 5 && total <= 1440) {
      applySchedule(true, total)
    }
  }

  function formatBytes(bytes) {
    var val = Number(bytes)
    if (!isFinite(val) || val < 0) return "0 B"
    var units = ["B", "KB", "MB", "GB", "TB", "PB"]
    var idx = 0
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024
      idx += 1
    }
    var decimals = idx >= 3 ? 1 : 0
    return val.toFixed(decimals) + " " + units[idx]
  }

  function displayPath(path) {
    var p = String(path || "")
    if (p.indexOf(homeDir + "/") === 0) return "~" + p.slice(homeDir.length)
    return p
  }

  function shellSingleQuote(text) {
    return "'" + String(text || "").replace(/'/g, "'\\''") + "'"
  }

  function sendNotification(title, body, critical) {
    if (!bar) return
    var urgency = critical ? "critical" : "normal"
    bar.run(
      "notify-send -a 'OmaGDrive' -u " + urgency + " "
      + shellSingleQuote(title) + " "
      + shellSingleQuote(body)
    )
  }

  function appendLog(line) {
    var clean = String(line || "").trim()
    if (clean === "") return
    clean = clean.replace(/^\d{4}\/\d{2}\/\d{2}\s+\d{2}:\d{2}:\d{2}\s+(INFO|NOTICE|ERROR)\s*:\s*/, "")
    var next = logLines.concat([clean])
    if (next.length > 7) next = next.slice(next.length - 7)
    logLines = next
  }

  function clearAccounts() {
    accounts = []
    selectedId = ""
    localSyncing = false
    externalSyncing = false
    recentSuccess = false
    resyncConfirmArmed = false
    autoTimerEnabled = false
    selectedMounted = false
    liveQuotaUsed = -1
    liveQuotaTotal = -1
    liveSummary = ""
    logLines = []
  }

  function loadAccounts(raw) {
    try {
      var parsed = JSON.parse(String(raw || "{}"))
      var list = Array.isArray(parsed.accounts) ? parsed.accounts : []
      if (list.length === 0) {
        clearAccounts()
        return
      }
      accounts = list
      var found = false
      for (var i = 0; i < accounts.length; i++) {
        if (accounts[i].id === selectedId) { found = true; break }
      }
      if (!found) {
        selectedId = accounts[0].id
        liveQuotaUsed = -1
        liveQuotaTotal = -1
        logLines = []
      }
      if (currentAccount) {
        liveSummary = String(currentAccount.lastSummary || "Listo")
      }
    } catch (e) {
      clearAccounts()
    }
  }

  function selectAccount(id) {
    if (selectedId === id) return
    selectedId = id
    resyncConfirmArmed = false
    resyncConfirmTimer.stop()
    showCustomSchedule = false
    liveQuotaUsed = -1
    liveQuotaTotal = -1
    logLines = []
    liveSummary = currentAccount ? String(currentAccount.lastSummary || "Listo") : ""
    refreshAccountRuntime()
  }

  function openApp() {
    popupOpen = false
    if (!bar) return
    bar.run("omagdrive")
  }

  function openFolder(path) {
    popupOpen = false
    if (!bar || !path) return
    bar.run("xdg-open " + shellSingleQuote(path))
  }

  function refreshAccountRuntime() {
    if (!currentAccount) return
    var acc = currentAccount
    if (!timerCheckProc.running) {
      var unit = acc.mode === "mount"
        ? ("omagdrive-mount-" + acc.id + ".service")
        : ("omagdrive-bisync-" + acc.id + ".timer")
      timerCheckProc.command = ["bash", "-c", "systemctl --user is-enabled " + shellSingleQuote(unit) + " 2>/dev/null || echo disabled"]
      timerCheckProc.running = true
    }
    if (acc.mode === "mount" && !mountCheckProc.running) {
      mountCheckProc.command = ["bash", "-c", "findmnt -n -o TARGET " + shellSingleQuote(acc.localPath) + " >/dev/null 2>&1 && echo mounted || echo unmounted"]
      mountCheckProc.running = true
    }
    if (!quotaProc.running) {
      quotaProc.command = ["bash", "-c", "/usr/bin/rclone about " + shellSingleQuote(acc.remote) + " --json 2>/dev/null | tr -d '\\r\\n'"]
      quotaProc.running = true
    }
  }

  function toggleAutoUnit() {
    if (!currentAccount) return
    var acc = currentAccount
    if (acc.mode !== "mount") {
      applySchedule(!autoTimerEnabled, currentIntervalMins)
      return
    }
    if (timerToggleProc.running) return
    var unit = "omagdrive-mount-" + acc.id + ".service"
    var nextEnable = !autoTimerEnabled
    autoTimerEnabled = nextEnable
    var action = nextEnable ? "enable" : "disable"
    timerToggleProc.command = [
      "bash", "-c",
      "systemctl --user " + action + " " + shellSingleQuote(unit) + " >/dev/null 2>&1 && " + (nextEnable ? "echo enabled" : "echo disabled") + " || echo disabled"
    ]
    timerToggleProc.running = true
  }

  function toggleMount() {
    if (!currentAccount || !bar) return
    var acc = currentAccount
    var unit = "omagdrive-mount-" + acc.id + ".service"
    if (selectedMounted) {
      appendLog("Subiendo cambios pendientes y desmontando…")
      bar.run("systemctl --user stop " + shellSingleQuote(unit))
    } else {
      appendLog("Montando unidad en la nube…")
      bar.run("systemctl --user start " + shellSingleQuote(unit))
    }
    mountRecheckTimer.restart()
  }

  function syncPrimary() {
    if (currentAccount && currentAccount.mode === "bisync") {
      startSync(currentAccount, "bisync")
      return
    }
    for (var i = 0; i < accounts.length; i++) {
      if (accounts[i].mode === "bisync") {
        startSync(accounts[i], "bisync")
        return
      }
    }
    openApp()
  }

  function startSync(acc, mode) {
    if (!acc || syncing) {
      if (syncing) sendNotification("OmaGDrive", "Ya hay una sincronización en curso", false)
      return
    }
    var m = mode || "bisync"
    syncMode = m
    resyncConfirmArmed = false
    resyncConfirmTimer.stop()
    localSyncing = true
    recentSuccess = false
    syncingName = acc.name || "Google Drive"
    logLines = [
      m === "dry-run" ? "Iniciando simulación (--dry-run)…"
        : (m === "resync" ? "Iniciando recuperación (--resync)…" : "Iniciando bisync con Google Drive…")
    ]
    liveSummary = logLines[0]

    var extra = m === "dry-run" ? " --dry-run" : (m === "resync" ? " --resync" : "")
    var cmd = "omagdrive --sync " + shellSingleQuote(acc.id) + extra + " 2>&1"
    syncProc.command = ["bash", "-c", cmd]
    syncProc.running = true
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      if (bar) bar.hideTooltip(root)
      clockTick += 1
      cfgFile.reload()
      refreshAccountRuntime()
      if (!localSyncing && !lockProbe.running) lockProbe.running = true
    } else {
      resyncConfirmArmed = false
      resyncConfirmTimer.stop()
      showCustomSchedule = false
    }
  }

  Component.onDestruction: if (bar) bar.hideTooltip(root)

  FileView {
    id: cfgFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadAccounts(text())
    onLoadFailed: root.clearAccounts()
    onFileChanged: reload()
  }

  // Detect newly created or removed accounts.json (e.g. after first-time onboarding or reset)
  Timer {
    interval: 5000
    repeat: true
    running: (!root.bar || (!root.bar.barHidden && !root.bar.sessionLocked)) && !root.syncing
    onTriggered: cfgFile.reload()
  }

  Timer {
    id: recentSuccessTimer
    interval: 5000
    repeat: false
    onTriggered: root.recentSuccess = false
  }

  Timer {
    id: resyncConfirmTimer
    interval: 8000
    repeat: false
    onTriggered: root.resyncConfirmArmed = false
  }

  Timer {
    id: mountRecheckTimer
    interval: 1500
    repeat: false
    onTriggered: root.refreshAccountRuntime()
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.effectiveLastSyncMs > 0
    onTriggered: root.clockTick += 1
  }

  // Lightweight probe so bar icon spins while OmaGDrive app or systemd timer is syncing
  Timer {
    interval: 4000
    repeat: true
    running: !root.localSyncing && root.accounts.length > 0 && (!root.bar || (!root.bar.barHidden && !root.bar.sessionLocked))
    onTriggered: if (!lockProbe.running) lockProbe.running = true
  }

  Process {
    id: lockProbe
    property bool sawOutput: false
    onRunningChanged: if (running) sawOutput = false
    command: [
      "bash", "-c",
      "busy=free; for f in /tmp/omagdrive-*.lock; do [ -e \"$f\" ] || continue; if ! /usr/bin/flock -s -n \"$f\" true 2>/dev/null; then busy=busy; break; fi; done; echo $busy"
    ]
    stdout: SplitParser {
      onRead: function(line) {
        lockProbe.sawOutput = true
        var wasExt = root.externalSyncing
        var nowBusy = String(line || "").trim() === "busy"
        root.externalSyncing = nowBusy
        if (wasExt && !nowBusy) cfgFile.reload()
      }
    }
    onExited: if (!sawOutput) root.externalSyncing = false
  }

  Process {
    id: quotaProc
    stdout: SplitParser {
      onRead: function(line) {
        var raw = String(line || "").trim()
        if (raw === "") return
        try {
          var data = JSON.parse(raw)
          if (typeof data.used === "number" && isFinite(data.used)) root.liveQuotaUsed = data.used
          if (typeof data.total === "number" && isFinite(data.total)) root.liveQuotaTotal = data.total
        } catch (e) {}
      }
    }
  }

  Process {
    id: timerCheckProc
    stdout: SplitParser {
      onRead: function(line) {
        root.autoTimerEnabled = String(line || "").trim() === "enabled"
      }
    }
  }

  Process {
    id: timerToggleProc
    stdout: SplitParser {
      onRead: function(line) {
        root.autoTimerEnabled = String(line || "").trim() === "enabled"
      }
    }
  }

  Process {
    id: scheduleProc
    property string pendingLabel: ""
    onExited: function(code) {
      if (code === 0) {
        if (pendingLabel !== "") root.appendLog("✓ " + pendingLabel)
        cfgFile.reload()
        root.refreshAccountRuntime()
      } else {
        root.appendLog("✗ No se pudo actualizar la frecuencia.")
      }
    }
  }

  Process {
    id: mountCheckProc
    stdout: SplitParser {
      onRead: function(line) {
        root.selectedMounted = String(line || "").trim() === "mounted"
      }
    }
  }

  Process {
    id: syncProc
    stdout: SplitParser {
      onRead: function(line) {
        root.appendLog(line)
      }
    }
    onExited: function(code) {
      var mode = root.syncMode
      var label = root.syncingName
      root.localSyncing = false
      root.syncMode = "bisync"
      root.syncingName = ""

      if (code === 0) {
        if (mode === "dry-run") {
          root.liveSummary = "Simulación completada (sin cambios)"
          root.appendLog("✓ Simulación terminada sin errores.")
          root.sendNotification("OmaGDrive · " + label, "Simulación completada sin modificar archivos", false)
        } else {
          root.liveSummary = mode === "resync" ? "Recuperación (--resync) completada" : "Sincronización completada con éxito"
          root.recentSuccess = true
          recentSuccessTimer.restart()
          root.appendLog(mode === "resync" ? "✓ Recuperación completada." : "✓ Sincronización completada.")
          root.sendNotification("OmaGDrive · " + label, root.liveSummary, false)
          if (root.popupOpen) root.refreshAccountRuntime()
        }
      } else if (code === 98) {
        root.liveSummary = "Carpeta renombrada o movida. Abre OmaGDrive para actualizar."
        root.appendLog("⚠ Carpeta no encontrada. Sincronización detenida por seguridad.")
        root.sendNotification("OmaGDrive · " + label, "La carpeta fue renombrada o movida. Abre OmaGDrive para actualizar la ruta.", true)
      } else if (code === 99) {
        root.liveSummary = "Ya hay una sincronización en curso"
        root.appendLog("Aviso: otra sincronización está activa.")
        root.sendNotification("OmaGDrive · " + label, "Ya hay una sincronización en curso", false)
      } else {
        root.liveSummary = "Error al sincronizar (código " + code + ")"
        root.appendLog("✗ Error (código " + code + ").")
        root.sendNotification("OmaGDrive · " + label, "Error al sincronizar. Revisa el registro o abre OmaGDrive.", true)
      }
    }
  }

  // Mini Omarchy-box G logo component (live theme colors)
  component OmaGLogo: Canvas {
    id: logoCanvas
    property color frameColor: root.barFg
    property color glyphColor: root.barFg

    onFrameColorChanged: requestPaint()
    onGlyphColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var s = Math.min(width, height) / 64.0
      ctx.scale(s, s)

      ctx.strokeStyle = frameColor
      ctx.lineWidth = 6
      ctx.lineCap = "square"
      ctx.lineJoin = "miter"

      ctx.beginPath()
      ctx.moveTo(6, 25); ctx.lineTo(6, 6); ctx.lineTo(26, 6)
      ctx.stroke()

      ctx.beginPath()
      ctx.moveTo(38, 6); ctx.lineTo(58, 6); ctx.lineTo(58, 58); ctx.lineTo(42, 58)
      ctx.stroke()

      ctx.beginPath()
      ctx.moveTo(30, 58); ctx.lineTo(6, 58); ctx.lineTo(6, 37)
      ctx.stroke()

      ctx.fillStyle = glyphColor
      ctx.beginPath()
      ctx.moveTo(22, 17)
      ctx.lineTo(46, 17)
      ctx.lineTo(46, 23)
      ctx.lineTo(24, 23)
      ctx.lineTo(24, 41)
      ctx.lineTo(40, 41)
      ctx.lineTo(40, 36)
      ctx.lineTo(31, 36)
      ctx.lineTo(31, 30)
      ctx.lineTo(46, 30)
      ctx.lineTo(46, 47)
      ctx.lineTo(22, 47)
      ctx.lineTo(18, 43)
      ctx.lineTo(18, 21)
      ctx.closePath()
      ctx.fill()
    }
  }

  // Bar icon: Omarchy-box G (idle/error), brief check (just synced), OR spinning sync icon
  Item {
    anchors.centerIn: parent
    width: 16
    height: 16

    OmaGLogo {
      anchors.centerIn: parent
      width: 14
      height: 14
      visible: !root.syncing && !root.recentSuccess
      frameColor: root.hasAnyError ? root.urgentColor : root.barFg
      glyphColor: root.hasAnyError ? root.urgentColor : root.barFg
    }

    Text {
      anchors.centerIn: parent
      visible: !root.syncing && root.recentSuccess
      text: "󰅠"
      color: Commons.Color.accent
      font.family: root.fontName
      font.pixelSize: 14
    }

    // Mathematically centered dual-arc sync spinner (zero wobble when rotating)
    Canvas {
      id: spinGlyph
      anchors.centerIn: parent
      width: 15
      height: 15
      visible: root.syncing
      transformOrigin: Item.Center

      property color strokeColor: Commons.Color.accent
      onStrokeColorChanged: requestPaint()
      onVisibleChanged: if (visible) requestPaint()

      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var s = Math.min(width, height) / 64.0
        ctx.scale(s, s)
        ctx.translate(32, 32)

        ctx.strokeStyle = strokeColor
        ctx.fillStyle = strokeColor
        ctx.lineWidth = 6.5
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        // Draw two 180-degree symmetric arcs + arrowheads around exact (0, 0)
        for (var i = 0; i < 2; i++) {
          ctx.beginPath()
          ctx.arc(0, 0, 20, -2.55, -0.45, false)
          ctx.stroke()

          // Arrowhead at end of arc (-0.45 rad) pointing clockwise
          ctx.save()
          ctx.rotate(-0.45)
          ctx.beginPath()
          ctx.moveTo(20, 4)
          ctx.lineTo(12, -8)
          ctx.lineTo(28, -8)
          ctx.closePath()
          ctx.fill()
          ctx.restore()

          ctx.rotate(Math.PI)
        }
      }

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 1100
        loops: Animation.Infinite
        running: root.syncing
        onRunningChanged: if (!running) spinGlyph.rotation = 0
      }
    }
  }

  MouseArea {
    id: barMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (mouse.button === Qt.MiddleButton) root.openApp()
      else if (mouse.button === Qt.RightButton) root.syncPrimary()
      else root.popupOpen = !root.popupOpen
    }
    onEntered: {
      root.clockTick += 1
      if (root.bar && !root.popupOpen) root.bar.showTooltip(root, root.tooltipText)
    }
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: keyCatcher
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(col.implicitHeight)

    Item {
      id: keyCatcher
      Keys.onEscapePressed: root.close()
    }

    Column {
      id: col
      width: parent.width
      spacing: Style.space(10)

      // Header with Omarchy-box G logo, status & last sync time
      Row {
        width: parent.width
        spacing: Style.space(9)

        OmaGLogo {
          width: 22
          height: 22
          frameColor: root.syncing ? Commons.Color.accent : (root.effectiveStatus === "error" ? root.urgentColor : Commons.Color.accent)
          glyphColor: root.fg
          anchors.verticalCenter: parent.verticalCenter
        }

        Column {
          width: parent.width - Style.space(32)
          spacing: Style.space(2)

          Text {
            text: root.currentAccount
              ? ("OmaGDrive · " + root.currentAccount.name)
              : "OmaGDrive"
            color: root.fg
            font.family: root.fontName
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            visible: !!root.currentAccount && String(root.currentAccount.email || "") !== ""
            text: root.currentAccount ? String(root.currentAccount.email || "") : ""
            color: Commons.Color.accent
            font.family: root.fontName
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            text: root.statusLine
            color: root.effectiveStatus === "error" && !root.syncing ? root.urgentColor : (root.syncing ? Commons.Color.accent : root.fgMuted)
            font.family: root.fontName
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
          }
        }
      }

      // Account switcher pills (shown only when 2+ accounts exist)
      Flow {
        visible: root.accounts.length > 1
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.accounts

          Button {
            required property var modelData
            text: modelData.name
            fontFamily: root.fontName
            fontSize: Style.font.caption
            foreground: root.fg
            bordered: true
            selected: root.currentAccount && root.currentAccount.id === modelData.id
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(3)
            onClicked: root.selectAccount(modelData.id)
          }
        }
      }

      // Empty state
      Text {
        visible: !root.currentAccount
        width: parent.width
        text: "Aún no hay cuentas configuradas. Abre OmaGDrive para conectar tu primera cuenta."
        color: root.fgMuted
        font.family: root.fontName
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
      }

      // Action buttons for active account
      Row {
        visible: !!root.currentAccount
        width: parent.width
        spacing: Style.space(6)
        readonly property bool isBisync: root.currentAccount && root.currentAccount.mode !== "mount"
        readonly property real btnW3: Math.floor((width - spacing * 2) / 3)
        readonly property real btnW2: Math.floor((width - spacing) / 2)

        Button {
          visible: parent.isBisync
          width: parent.btnW3
          text: root.syncing ? "En curso…" : "Sincronizar"
          fontFamily: root.fontName
          fontSize: Style.font.bodySmall
          foreground: root.fg
          bordered: true
          selected: root.syncing
          enabled: !root.syncing
          opacity: enabled ? 1.0 : 0.6
          horizontalPadding: Style.space(4)
          verticalPadding: Style.space(5)
          onClicked: root.startSync(root.currentAccount, "bisync")
        }

        Button {
          visible: parent.isBisync
          width: parent.btnW3
          text: "Simular"
          fontFamily: root.fontName
          fontSize: Style.font.bodySmall
          foreground: root.fg
          bordered: true
          enabled: !root.syncing
          opacity: enabled ? 1.0 : 0.45
          horizontalPadding: Style.space(4)
          verticalPadding: Style.space(5)
          onClicked: root.startSync(root.currentAccount, "dry-run")
        }

        Button {
          visible: !parent.isBisync
          width: parent.btnW2
          text: root.selectedMounted ? "Desmontar" : "Montar"
          fontFamily: root.fontName
          fontSize: Style.font.bodySmall
          foreground: root.fg
          bordered: true
          selected: root.selectedMounted
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(5)
          onClicked: root.toggleMount()
        }

        Button {
          width: parent.isBisync
            ? (parent.width - parent.btnW3 * 2 - parent.spacing * 2)
            : (parent.width - parent.btnW2 - parent.spacing)
          iconText: "󰉋"
          text: "Carpeta"
          fontFamily: root.fontName
          fontSize: Style.font.bodySmall
          foreground: root.fg
          bordered: true
          horizontalPadding: Style.space(4)
          verticalPadding: Style.space(5)
          onClicked: if (root.currentAccount) root.openFolder(root.currentAccount.localPath)
        }
      }

      // Safe 2-step --resync recovery (shown ONLY on bisync error)
      Column {
        width: parent.width
        spacing: Style.space(6)
        visible: !!root.currentAccount && root.currentAccount.mode !== "mount" && root.effectiveStatus === "error" && !root.syncing

        Button {
          visible: !root.resyncConfirmArmed
          width: parent.width
          text: "Recuperar estado (--resync)"
          fontFamily: root.fontName
          fontSize: Style.font.bodySmall
          foreground: root.urgentColor
          bordered: true
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(5)
          onClicked: {
            root.resyncConfirmArmed = true
            resyncConfirmTimer.restart()
          }
        }

        Row {
          visible: root.resyncConfirmArmed
          width: parent.width
          spacing: Style.space(6)
          readonly property real halfW: Math.floor((width - spacing) / 2)

          Button {
            width: parent.halfW
            text: "Confirmar --resync"
            fontFamily: root.fontName
            fontSize: Style.font.bodySmall
            foreground: root.urgentColor
            bordered: true
            selected: true
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(5)
            onClicked: root.startSync(root.currentAccount, "resync")
          }

          Button {
            width: parent.width - parent.halfW - parent.spacing
            text: "Cancelar"
            fontFamily: root.fontName
            fontSize: Style.font.bodySmall
            foreground: root.fg
            bordered: true
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(5)
            onClicked: {
              root.resyncConfirmArmed = false
              resyncConfirmTimer.stop()
            }
          }
        }
      }

      // Storage quota bar
      Column {
        width: parent.width
        spacing: Style.space(4)
        visible: !!root.currentAccount && root.hasQuota

        Item {
          width: parent.width
          height: quotaTitle.implicitHeight

          Text {
            id: quotaTitle
            anchors.left: parent.left
            text: "Almacenamiento"
            color: root.fgSubtle
            font.family: root.fontName
            font.pixelSize: Style.font.caption
          }

          Text {
            anchors.right: parent.right
            text: root.formatBytes(root.effectiveQuotaUsed) + " / " + root.formatBytes(root.effectiveQuotaTotal)
            color: root.fgMuted
            font.family: root.fontName
            font.pixelSize: Style.font.caption
          }
        }

        Rectangle {
          width: parent.width
          height: 4
          radius: 2
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.16)

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            radius: 2
            color: root.quotaRatio > 0.9 ? root.urgentColor : root.fg
            width: root.effectiveQuotaUsed > 0 ? Math.max(4, Math.round(parent.width * root.quotaRatio)) : 0

            Behavior on width {
              NumberAnimation { duration: 200; easing.type: Easing.OutQuad }
            }
          }
        }
      }

      PanelSeparator {
        visible: !!root.currentAccount
        foreground: root.fg
      }

      // Sync target path, mode & auto-sync/auto-mount toggle
      Column {
        visible: !!root.currentAccount
        width: parent.width
        spacing: Style.space(6)

        Text {
          width: parent.width
          text: root.currentAccount
            ? (root.currentAccount.remote + "  ↔  " + root.displayPath(root.currentAccount.localPath))
            : ""
          color: root.fgSubtle
          font.family: root.fontName
          font.pixelSize: Style.font.caption
          elide: Text.ElideMiddle
        }

        Row {
          width: parent.width
          spacing: Style.space(8)

          Text {
            text: root.currentAccount && root.currentAccount.mode === "mount"
              ? "Montar al iniciar sesión"
              : (root.autoTimerEnabled
                ? ("Sync automático (cada " + root.formatIntervalLabel(root.currentIntervalMins) + ")")
                : "Sync automático (Manual)")
            color: root.fg
            font.family: root.fontName
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - autoUnitSwitch.implicitWidth - Style.space(8)
            elide: Text.ElideRight
          }

          ToggleSwitch {
            id: autoUnitSwitch
            checked: root.autoTimerEnabled
            foreground: root.fg
            anchors.verticalCenter: parent.verticalCenter
            onToggled: root.toggleAutoUnit()
          }
        }

        // Quick & custom sync frequency selector (bisync mode) — 2 centered rows
        Column {
          visible: !!root.currentAccount && root.currentAccount.mode !== "mount"
          width: parent.width
          spacing: Style.space(5)

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)

            Repeater {
              model: [
                { label: "5m", mins: 5 },
                { label: "15m", mins: 15 },
                { label: "30m", mins: 30 },
                { label: "60m", mins: 60 }
              ]

              Button {
                required property var modelData
                readonly property bool active: !root.showCustomSchedule
                  && root.autoTimerEnabled
                  && root.currentIntervalMins === modelData.mins
                text: modelData.label
                fontFamily: root.fontName
                fontSize: Style.font.caption
                foreground: root.fg
                bordered: true
                selected: active
                horizontalPadding: Style.space(10)
                verticalPadding: Style.space(3)
                onClicked: root.applySchedule(true, modelData.mins)
              }
            }
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)

            Button {
              readonly property bool active: !root.showCustomSchedule && !root.autoTimerEnabled
              text: "Manual"
              fontFamily: root.fontName
              fontSize: Style.font.caption
              foreground: root.fg
              bordered: true
              selected: active
              horizontalPadding: Style.space(10)
              verticalPadding: Style.space(3)
              onClicked: root.applySchedule(false, root.currentIntervalMins)
            }

            Button {
              text: root.currentHasCustomInterval ? (root.formatIntervalLabel(root.currentIntervalMins) + " ✎") : "Personalizado"
              fontFamily: root.fontName
              fontSize: Style.font.caption
              foreground: root.fg
              bordered: true
              selected: root.showCustomSchedule || root.currentHasCustomInterval
              horizontalPadding: Style.space(10)
              verticalPadding: Style.space(3)
              onClicked: {
                root.showCustomSchedule = !root.showCustomSchedule
                if (root.showCustomSchedule) {
                  root.customHoursText = String(Math.floor(root.currentIntervalMins / 60))
                  root.customMinutesText = String(root.currentIntervalMins % 60)
                  panelMinInput.forceActiveFocus()
                }
              }
            }
          }
        }

        // Inline Hours + Minutes editor inside popup (centered)
        Column {
          visible: !!root.currentAccount && root.currentAccount.mode !== "mount" && root.showCustomSchedule
          width: parent.width
          spacing: Style.space(5)

          readonly property int totalMins: root.parsedCustomMinutes()
          readonly property bool validTotal: totalMins >= 5 && totalMins <= 1440

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(5)

            Text {
              text: "Cada"
              color: root.fgMuted
              font.family: root.fontName
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
              width: Style.space(42)
              height: Style.space(24)
              radius: 5
              color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
              border.width: 1
              border.color: panelHourInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.25)

              TextInput {
                id: panelHourInput
                anchors.fill: parent
                horizontalAlignment: TextInput.AlignHCenter
                verticalAlignment: TextInput.AlignVCenter
                color: root.fg
                font.family: root.fontName
                font.pixelSize: Style.font.caption
                text: root.customHoursText
                validator: IntValidator { bottom: 0; top: 24 }
                selectByMouse: true
                onTextEdited: root.customHoursText = text
                onAccepted: root.applyCustomSchedule()
                Keys.onEscapePressed: root.close()
              }
            }

            Text {
              text: "h"
              color: root.fgMuted
              font.family: root.fontName
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
              width: Style.space(42)
              height: Style.space(24)
              radius: 5
              color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
              border.width: 1
              border.color: panelMinInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.25)

              TextInput {
                id: panelMinInput
                anchors.fill: parent
                horizontalAlignment: TextInput.AlignHCenter
                verticalAlignment: TextInput.AlignVCenter
                color: root.fg
                font.family: root.fontName
                font.pixelSize: Style.font.caption
                text: root.customMinutesText
                validator: IntValidator { bottom: 0; top: 59 }
                selectByMouse: true
                onTextEdited: root.customMinutesText = text
                onAccepted: root.applyCustomSchedule()
                Keys.onEscapePressed: root.close()
              }
            }

            Text {
              text: "min"
              color: root.fgMuted
              font.family: root.fontName
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }

            Button {
              text: "Aplicar"
              fontFamily: root.fontName
              fontSize: Style.font.caption
              foreground: root.fg
              bordered: true
              selected: parent.parent.validTotal
              enabled: parent.parent.validTotal && !scheduleProc.running
              opacity: enabled ? 1.0 : 0.45
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(3)
              onClicked: root.applyCustomSchedule()
            }
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: parent.validTotal ? "Rango permitido: 5 min – 24 h" : "Ingresa entre 5 min y 24 h (máx. 24 h 0 min)"
            color: parent.validTotal ? root.fgSubtle : root.urgentColor
            font.family: root.fontName
            font.pixelSize: Style.font.caption
          }
        }
      }

      PanelSeparator {
        visible: !!root.currentAccount
        foreground: root.fg
      }

      // Live / recent log box
      BorderSurface {
        visible: !!root.currentAccount
        width: parent.width
        implicitHeight: Math.max(Style.space(42), logCol.implicitHeight + Style.space(14))
        height: implicitHeight
        radius: Style.cornerRadius
        color: Style.normalFillFor(root.fg, Commons.Color.accent)
        borderSpec: Border.controlSpec("normal", root.fg, Commons.Color.accent)

        Column {
          id: logCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(7)
          spacing: Style.space(2)

          Text {
            visible: root.logLines.length === 0
            width: parent.width
            text: root.liveSummary !== "" ? root.liveSummary : (root.currentAccount ? String(root.currentAccount.lastSummary || "Listo") : "Listo")
            color: root.fgMuted
            font.family: root.fontName
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Repeater {
            model: root.logLines

            Text {
              required property string modelData
              width: logCol.width
              textFormat: Text.PlainText
              text: modelData
              color: root.fgMuted
              font.family: root.fontName
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }
      }

      // Open full desktop app button
      Button {
        width: parent.width
        text: "Abrir OmaGDrive"
        fontFamily: root.fontName
        fontSize: Style.font.bodySmall
        foreground: root.fg
        bordered: true
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(5)
        onClicked: root.openApp()
      }
    }
  }
}
