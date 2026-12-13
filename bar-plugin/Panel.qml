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
  property bool syncing: false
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
    if (syncing) return "OmaGDrive · Sincronizando " + syncingName + "…"
    if (count === 0) return "OmaGDrive · Sin cuentas configuradas\nClic para abrir la app"
    return "OmaGDrive · " + count + (count === 1 ? " cuenta" : " cuentas")
      + "\nClic izq: Panel · Clic der: Abrir OmaGDrive"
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

  function syncNow(acc) {
    if (!acc || syncing) return
    if (acc.mode === "mount") {
      if (bar) bar.run("systemctl --user start omagdrive-mount-" + acc.id + ".service")
      return
    }
    syncing = true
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

  Process {
    id: syncProc
    onExited: function(code) {
      var label = root.syncingName
      root.syncing = false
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

  Item {
    anchors.centerIn: parent
    width: 18
    height: 18

    Text {
      id: glyph
      anchors.centerIn: parent
      text: root.syncing ? "󰑓" : (root.hasError ? "󰅤" : "󰊭")
      color: root.syncing ? Commons.Color.accent : (root.hasError ? root.urgentColor : root.barFg)
      font.family: root.fontName
      font.pixelSize: 14

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 1200
        loops: Animation.Infinite
        running: root.syncing
        onRunningChanged: if (!running) glyph.rotation = 0
      }
    }
  }

  MouseArea {
    id: barMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.openApp()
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
    contentWidth: popup.fittedContentWidth(Style.space(300))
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
        spacing: Style.space(8)

        Text {
          text: "󰊭"
          color: Commons.Color.accent
          font.family: root.fontName
          font.pixelSize: Style.font.iconLarge
          anchors.verticalCenter: parent.verticalCenter
        }

        Column {
          width: parent.width - Style.space(30)
          spacing: Style.space(1)

          Text {
            text: "OmaGDrive"
            color: root.fg
            font.family: root.fontName
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            text: root.syncing ? ("Sincronizando " + root.syncingName + "…") : "~/OmaGDrive"
            color: root.fgMuted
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
              width: parent.width - Style.space(98)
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
