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
  property bool popupOpen: false
  property bool localSyncing: false
  property bool externalSyncing: false
  readonly property bool syncing: localSyncing || externalSyncing
  property string syncingName: ""

  readonly property bool hasError: {
    for (var i = 0; i < accounts.length; i++) {
      if (accounts[i].lastStatus === "error") return true
    }
    return false
  }
  readonly property bool tooltipHovered: visible && opacity > 0 && !popupOpen && barMouse.containsMouse
  readonly property string tooltipText: {
    var count = accounts.length
    if (syncing) return "OmaGDrive · Sincronizando" + (syncingName !== "" ? (" " + syncingName) : "") + "…"
    if (count === 0) return "OmaGDrive · Sin cuentas configuradas\nClic para abrir la app"
    return "OmaGDrive · " + count + (count === 1 ? " cuenta" : " cuentas")
      + "\nClic izq: Panel · Clic der: Sincronizar · Clic medio: Abrir app"
  }

  implicitWidth: 26
  implicitHeight: bar ? bar.barSize : 26

  function close() {
    popupOpen = false
  }

  function shellSingleQuote(text) {
    return "'" + String(text || "").replace(/'/g, "'\\''") + "'"
  }

  function loadAccounts(raw) {
    try {
      var parsed = JSON.parse(String(raw || "{}"))
      accounts = Array.isArray(parsed.accounts) ? parsed.accounts : []
    } catch (e) {
      accounts = []
    }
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

  function syncPrimary() {
    for (var i = 0; i < accounts.length; i++) {
      if (accounts[i].mode === "bisync") {
        syncNow(accounts[i])
        return
      }
    }
    openApp()
  }

  function syncNow(acc) {
    if (!acc || syncing) return
    if (acc.mode === "mount") {
      if (bar) bar.run("systemctl --user start omagdrive-mount-" + acc.id + ".service")
      return
    }
    localSyncing = true
    syncingName = acc.name || "Google Drive"
    var lock = "/tmp/omagdrive-" + acc.id + ".lock"
    var cmd = "/usr/bin/flock -E 99 -n " + shellSingleQuote(lock)
      + " /usr/bin/rclone bisync " + shellSingleQuote(acc.remote) + " " + shellSingleQuote(acc.localPath)
      + " --check-first --verbose --fast-list"
    if (Array.isArray(acc.excludes)) {
      for (var i = 0; i < acc.excludes.length; i++) {
        cmd += " --exclude " + shellSingleQuote(acc.excludes[i])
      }
    }
    syncProc.command = ["bash", "-c", cmd]
    syncProc.running = true
  }

  onPopupOpenChanged: if (popupOpen && bar) bar.hideTooltip(root)
  Component.onDestruction: if (bar) bar.hideTooltip(root)

  FileView {
    id: cfgFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadAccounts(text())
    onFileChanged: reload()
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
    command: [
      "bash", "-c",
      "busy=free; for f in /tmp/omagdrive-*.lock; do [ -e \"$f\" ] || continue; if ! /usr/bin/flock -n \"$f\" true 2>/dev/null; then busy=busy; break; fi; done; echo $busy"
    ]
    stdout: SplitParser {
      onRead: function(line) {
        root.externalSyncing = String(line || "").trim() === "busy"
      }
    }
  }

  Process {
    id: syncProc
    onExited: function(code) {
      var label = root.syncingName
      root.localSyncing = false
      root.syncingName = ""
      if (!root.bar) return
      if (code === 0) {
        root.bar.run("notify-send -a 'OmaGDrive' " + root.shellSingleQuote("OmaGDrive · " + label) + " 'Sincronización completada'")
      } else if (code === 99) {
        root.bar.run("notify-send -a 'OmaGDrive' " + root.shellSingleQuote("OmaGDrive · " + label) + " 'Ya hay una sincronización en curso'")
      } else {
        root.bar.run("notify-send -a 'OmaGDrive' -u critical " + root.shellSingleQuote("OmaGDrive · " + label) + " 'Error al sincronizar. Abre OmaGDrive para detalles.'")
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

  // Bar icon: Omarchy-box G (idle/error) OR spinning sync icon (active sync)
  Item {
    anchors.centerIn: parent
    width: 16
    height: 16

    OmaGLogo {
      anchors.centerIn: parent
      width: 14
      height: 14
      visible: !root.syncing
      frameColor: root.hasError ? root.urgentColor : root.barFg
      glyphColor: root.hasError ? root.urgentColor : root.barFg
    }

    Text {
      id: spinGlyph
      anchors.centerIn: parent
      visible: root.syncing
      text: "󰑓"
      color: Commons.Color.accent
      font.family: root.fontName
      font.pixelSize: 14

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 1200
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
    onEntered: if (root.bar && !root.popupOpen) root.bar.showTooltip(root, root.tooltipText)
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: keyCatcher
    contentWidth: popup.fittedContentWidth(Style.space(304))
    contentHeight: popup.fittedContentHeight(col.implicitHeight)

    Item {
      id: keyCatcher
      Keys.onEscapePressed: root.close()
    }

    Column {
      id: col
      width: parent.width
      spacing: Style.space(10)

      Row {
        width: parent.width
        spacing: Style.space(9)

        OmaGLogo {
          width: 22
          height: 22
          frameColor: Commons.Color.accent
          glyphColor: root.fg
          anchors.verticalCenter: parent.verticalCenter
        }

        Column {
          width: parent.width - Style.space(32)
          spacing: Style.space(1)

          Text {
            text: "OmaGDrive"
            color: root.fg
            font.family: root.fontName
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            text: root.syncing
              ? ("Sincronizando" + (root.syncingName !== "" ? (" " + root.syncingName) : "") + "…")
              : "~/OmaGDrive"
            color: root.syncing ? Commons.Color.accent : root.fgMuted
            font.family: root.fontName
            font.pixelSize: Style.font.caption
          }
        }
      }

      PanelSeparator { foreground: root.fg }

      Text {
        visible: root.accounts.length === 0
        width: parent.width
        text: "Aún no hay cuentas configuradas. Abre OmaGDrive para conectar tu primera cuenta."
        color: root.fgMuted
        font.family: root.fontName
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
      }

      Repeater {
        model: root.accounts

        BorderSurface {
          required property var modelData
          width: col.width
          height: accRow.implicitHeight + Style.space(12)
          radius: Style.cornerRadius
          color: Style.normalFillFor(root.fg, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", root.fg, Commons.Color.accent)

          Row {
            id: accRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(6)

            Column {
              width: parent.width - Style.space(100)
              spacing: Style.space(1)
              anchors.verticalCenter: parent.verticalCenter

              Text {
                width: parent.width
                text: modelData.name
                color: root.fg
                font.family: root.fontName
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                text: modelData.mode === "mount" ? "Nube (Mount)" : "Copia local (Bisync)"
                color: root.fgSubtle
                font.family: root.fontName
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            Button {
              text: modelData.mode === "mount" ? "Montar" : "Sync"
              fontFamily: root.fontName
              fontSize: Style.font.caption
              foreground: root.fg
              bordered: true
              enabled: !root.syncing
              horizontalPadding: Style.space(6)
              verticalPadding: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              onClicked: root.syncNow(modelData)
            }

            Button {
              iconText: "󰉋"
              foreground: root.fg
              bordered: true
              horizontalPadding: Style.space(6)
              verticalPadding: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              onClicked: root.openFolder(modelData.localPath)
            }
          }
        }
      }

      PanelSeparator { foreground: root.fg }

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
