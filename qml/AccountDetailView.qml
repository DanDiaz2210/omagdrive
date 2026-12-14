import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
  id: root
  clip: true
  contentWidth: availableWidth

  property var account: null
  property bool resyncArmed: false
  property bool removeArmed: false
  property bool showExcludes: false
  property int clockTick: 0
  property bool showCustomSchedule: false
  property string customScheduleHours: "0"
  property string customScheduleMinutes: "10"
  readonly property bool accountHasCustomInterval: root.account !== null
    && root.account.autoEnabled
    && root.account.intervalMinutes !== 5
    && root.account.intervalMinutes !== 15
    && root.account.intervalMinutes !== 30
    && root.account.intervalMinutes !== 60

  function formatIntervalLabel(mins) {
    var h = Math.floor(mins / 60)
    var m = mins % 60
    if (h > 0 && m > 0) return h + "h " + m + "m"
    if (h > 0) return h + "h"
    return m + "m"
  }

  function parsedCustomScheduleMinutes() {
    var h = customScheduleHours.trim() === "" ? 0 : parseInt(customScheduleHours, 10)
    var m = customScheduleMinutes.trim() === "" ? 0 : parseInt(customScheduleMinutes, 10)
    if (isNaN(h) || isNaN(m) || h < 0 || m < 0 || h > 24 || m > 59) return -1
    return h * 60 + m
  }

  function applyCustomSchedule() {
    var total = parsedCustomScheduleMinutes()
    if (total >= 5 && total <= 1440 && root.account) {
      Drive.updateAccountSchedule(root.account.id, true, total)
      root.showCustomSchedule = false
    }
  }
  property string pendingTargetMode: ""
  property var detectedOpenApps: []
  property string renameInput: ""
  property string renameError: ""
  property string apiClientIdInput: ""
  property string apiClientSecretInput: ""
  property bool apiShowSecret: false
  property string apiDialogError: ""
  readonly property bool apiDialogPairIncomplete: (apiClientIdInput.trim() === "") !== (apiClientSecretInput.trim() === "")

  function openApiDialog() {
    if (!root.account || root.account.busy) return
    var creds = Drive.getRemoteApiCredentials(root.account.remote)
    root.apiClientIdInput = creds.clientId ? creds.clientId : ""
    root.apiClientSecretInput = creds.clientSecret ? creds.clientSecret : ""
    root.apiShowSecret = false
    root.apiDialogError = ""
    apiCredsDialog.open()
  }

  Connections {
    target: Drive
    function onOauthFinished(ok, rem, msg) {
      if (!apiCredsDialog.visible) return
      if (ok) {
        root.apiDialogError = ""
        apiCredsDialog.close()
      } else {
        root.apiDialogError = msg
      }
    }
  }

  function openRenameDialog() {
    if (!root.account || root.account.busy) return
    root.renameInput = root.account.name
    root.renameError = ""
    root.detectedOpenApps = Drive.openProcessesForAccount(root.account.id)
    renameDialog.open()
  }

  function requestModeSwitch(targetMode) {
    if (!root.account || root.account.busy || root.account.mode === targetMode) return
    root.pendingTargetMode = targetMode
    root.detectedOpenApps = Drive.openProcessesForAccount(root.account.id)
    modeSwitchDialog.open()
  }

  onAccountChanged: {
    resyncArmed = false
    removeArmed = false
    showCustomSchedule = false
  }

  Timer {
    id: resyncTimeout
    interval: 8000
    onTriggered: root.resyncArmed = false
  }

  Timer {
    id: removeTimeout
    interval: 8000
    onTriggered: root.removeArmed = false
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.account !== null && root.account.lastSyncMs > 0
    onTriggered: root.clockTick += 1
  }

  ColumnLayout {
    visible: root.account !== null
    width: root.availableWidth - 40
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    anchors.topMargin: 20
    anchors.bottomMargin: 24
    spacing: 14

    // Account Header + primary actions
    RowLayout {
      Layout.fillWidth: true
      spacing: 12

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 3

        RowLayout {
          spacing: 8
          Text {
            text: root.account ? root.account.name : ""
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 20
            font.bold: true
          }

          Rectangle {
            height: 20
            width: modeBadgeTxt.implicitWidth + 14
            radius: 10
            color: Theme.surface
            border.width: 1
            border.color: Theme.border

            Text {
              id: modeBadgeTxt
              anchors.centerIn: parent
              text: root.account && root.account.mode === "mount" ? "Nube" : "Copia local"
              color: Theme.accent
              font.family: Theme.fontFamily
              font.pixelSize: 10
              font.bold: true
            }
          }

          Rectangle {
            height: 20
            width: apiBadgeTxt.implicitWidth + 14
            radius: 10
            visible: root.account !== null
            color: apiBadgeMouse.containsMouse ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: root.account && root.account.hasCustomApi ? Theme.green : Theme.yellow

            Text {
              id: apiBadgeTxt
              anchors.centerIn: parent
              text: root.account && root.account.hasCustomApi ? "API propia" : "API global"
              color: root.account && root.account.hasCustomApi ? Theme.green : Theme.yellow
              font.family: Theme.fontFamily
              font.pixelSize: 10
              font.bold: true
            }

            MouseArea {
              id: apiBadgeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openApiDialog()
            }
          }

          Rectangle {
            height: 22
            width: renBtnTxt.implicitWidth + 14
            radius: 6
            visible: root.account && !root.account.busy && !root.account.folderMissing
            color: renBtnMouse.containsMouse ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: Theme.border

            Text {
              id: renBtnTxt
              anchors.centerIn: parent
              text: "Renombrar"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 10
            }

            MouseArea {
              id: renBtnMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openRenameDialog()
            }
          }
        }

        Text {
          visible: root.account && root.account.email !== ""
          Layout.fillWidth: true
          text: root.account ? root.account.email : ""
          color: Theme.accent
          font.family: Theme.monoFamily
          font.pixelSize: 11
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          text: root.account ? (root.account.remote + "  ↔  " + root.account.localPath) : ""
          color: Theme.muted
          font.family: Theme.monoFamily
          font.pixelSize: 11
          elide: Text.ElideMiddle
        }

        Text {
          Layout.fillWidth: true
          text: {
            var _ = root.clockTick
            if (!root.account) return ""
            return root.account.lastSummary + (root.account.lastSyncMs > 0 ? (" · " + Drive.formatRelativeTime(root.account.lastSyncMs)) : "")
          }
          color: root.account && root.account.lastStatus === "error" ? Theme.red : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 12
          elide: Text.ElideRight
        }
      }

      // Action buttons
      RowLayout {
        spacing: 8

        Button {
          visible: root.account && root.account.mode === "bisync"
          text: root.account && root.account.busy ? "En curso…" : "Sincronizar"
          enabled: root.account && !root.account.busy
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: true
          leftPadding: 14
          rightPadding: 14
          topPadding: 8
          bottomPadding: 8
          onClicked: Drive.syncAccount(root.account.id, "bisync")
          background: Rectangle {
            radius: 7
            color: parent.enabled ? Theme.accent : Theme.surface
            opacity: parent.enabled ? (parent.hovered ? 0.9 : 1.0) : 0.5
          }
          contentItem: Text {
            text: parent.text
            color: Theme.darkMode ? Theme.surfaceDeep : "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          visible: root.account && root.account.mode === "bisync"
          text: "Simular"
          enabled: root.account && !root.account.busy
          font.family: Theme.fontFamily
          font.pixelSize: 12
          leftPadding: 12
          rightPadding: 12
          topPadding: 8
          bottomPadding: 8
          onClicked: Drive.syncAccount(root.account.id, "dry-run")
          background: Rectangle {
            radius: 7
            color: parent.hovered ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          visible: root.account && root.account.mode === "mount"
          text: root.account && root.account.mounted ? "Desmontar" : "Montar"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: true
          leftPadding: 14
          rightPadding: 14
          topPadding: 8
          bottomPadding: 8
          onClicked: {
            if (root.account.mounted) Drive.unmountAccount(root.account.id)
            else Drive.mountAccount(root.account.id)
          }
          background: Rectangle {
            radius: 7
            color: root.account && root.account.mounted ? Theme.surface : Theme.accent
            border.width: root.account && root.account.mounted ? 1 : 0
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: root.account && root.account.mounted ? Theme.foreground : (Theme.darkMode ? Theme.surfaceDeep : "#ffffff")
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          text: "Abrir carpeta"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          leftPadding: 12
          rightPadding: 12
          topPadding: 8
          bottomPadding: 8
          onClicked: if (root.account) Drive.openAccountFolder(root.account.id)
          background: Rectangle {
            radius: 7
            color: parent.hovered ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }

    // Smart external-rename / missing-folder protection banner
    Rectangle {
      visible: root.account && root.account.folderMissing && !root.account.busy
      Layout.fillWidth: true
      implicitHeight: missingRow.implicitHeight + 18
      radius: 8
      color: Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.14)
      border.width: 1
      border.color: Theme.yellow

      RowLayout {
        id: missingRow
        anchors.fill: parent
        anchors.margins: 9
        spacing: 10

        Text {
          text: "󰀪"
          color: Theme.yellow
          font.family: Theme.monoFamily
          font.pixelSize: 16
          Layout.alignment: Qt.AlignTop
        }

        Text {
          Layout.fillWidth: true
          text: root.account && root.account.detectedRenamedName !== ""
            ? ("Detectamos que renombraste la carpeta a \"" + root.account.detectedRenamedName
               + "\" desde el explorador. La sincronización se pausó automáticamente para no recrear carpetas vacías ni perder datos.")
            : ("No se encontró la carpeta local (" + (root.account ? root.account.localPath : "")
               + "). La sincronización se pausó por seguridad. Si la renombraste fuera de ~/OmaGDrive, devuélvela a su sitio.")
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 11
          wrapMode: Text.WordWrap
        }

        Button {
          visible: root.account && root.account.detectedRenamedName !== ""
          text: "Adoptar \"" + (root.account ? root.account.detectedRenamedName : "") + "\""
          font.family: Theme.fontFamily
          font.pixelSize: 11
          font.bold: true
          onClicked: if (root.account) Drive.adoptRenamedFolder(root.account.id)
          background: Rectangle {
            radius: 6
            color: Theme.accent
          }
          contentItem: Text {
            text: parent.text
            color: Theme.darkMode ? Theme.surfaceDeep : "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }

    // Live download / sync progress bar card (visible during initial --resync and any active sync)
    Rectangle {
      id: syncProgressCard
      visible: root.account && root.account.busy
      Layout.fillWidth: true
      implicitHeight: progCol.implicitHeight + 22
      radius: 10
      color: Theme.surface
      border.width: 1
      border.color: Theme.accent

      readonly property int pct: root.account ? root.account.progressPercent : -1
      readonly property int remainingPct: pct >= 0 ? Math.max(0, 100 - pct) : -1

      ColumnLayout {
        id: progCol
        anchors.fill: parent
        anchors.margins: 11
        spacing: 8

        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          Text {
            Layout.fillWidth: true
            text: root.account && root.account.busyMode === "resync"
              ? "Descarga y sincronización inicial"
              : (root.account && root.account.busyMode === "dry-run"
                ? "Simulación de cambios (--dry-run)"
                : (root.account && root.account.busyMode === "switch-to-mount"
                  ? "Sincronización final antes de pasar a nube"
                  : (root.account && root.account.busyMode === "mount"
                    ? "Conectando con Google Drive…"
                    : "Sincronizando archivos")))
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            text: syncProgressCard.pct >= 0
              ? (syncProgressCard.pct + "% completado · " + syncProgressCard.remainingPct + "% restante")
              : "Analizando archivos…"
            color: Theme.accent
            font.family: Theme.monoFamily
            font.pixelSize: 11
            font.bold: true
          }
        }

        // Progress bar (determinate 0..100% OR indeterminate sliding pulse while scanning)
        Rectangle {
          id: progressTrack
          Layout.fillWidth: true
          height: 8
          radius: 4
          color: Theme.surfaceDeep
          clip: true

          // Determinate fill
          Rectangle {
            visible: syncProgressCard.pct >= 0
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            radius: 4
            color: Theme.accent
            width: Math.max(6, Math.round(parent.width * Math.max(0, Math.min(100, syncProgressCard.pct)) / 100))

            Behavior on width {
              NumberAnimation { duration: 220; easing.type: Easing.OutQuad }
            }
          }

          // Indeterminate pulse while rclone lists & compares directories
          Rectangle {
            id: pulseBar
            visible: syncProgressCard.pct < 0
            width: Math.round(parent.width * 0.28)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            radius: 4
            color: Theme.accent
            opacity: 0.85

            SequentialAnimation on x {
              running: pulseBar.visible && root.visible
              loops: Animation.Infinite
              NumberAnimation { from: -pulseBar.width; to: progressTrack.width; duration: 1300; easing.type: Easing.InOutQuad }
            }
          }
        }

        // Transfer stats (bytes, speed, ETA) & current file
        RowLayout {
          Layout.fillWidth: true
          spacing: 10

          Text {
            text: {
              if (!root.account) return ""
              var parts = []
              if (root.account.progressTransferred !== "") parts.push(root.account.progressTransferred)
              if (root.account.progressSpeed !== "") parts.push(root.account.progressSpeed)
              if (root.account.progressEta !== "") parts.push(root.account.progressEta)
              return parts.length > 0 ? parts.join(" · ") : "Comparando cambios entre Google Drive y tu equipo…"
            }
            color: Theme.muted
            font.family: Theme.monoFamily
            font.pixelSize: 11
          }

          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            visible: root.account && root.account.progressFile !== ""
            text: root.account ? root.account.progressFile : ""
            color: Theme.muted
            font.family: Theme.monoFamily
            font.pixelSize: 10
            elide: Text.ElideMiddle
          }
        }
      }
    }

    // 2-step --resync recovery banner (only visible on bisync error)
    Rectangle {
      visible: root.account && root.account.mode === "bisync" && root.account.lastStatus === "error" && !root.account.busy
      Layout.fillWidth: true
      implicitHeight: resyncRow.implicitHeight + 18
      radius: 8
      color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.12)
      border.width: 1
      border.color: Theme.red

      RowLayout {
        id: resyncRow
        anchors.fill: parent
        anchors.margins: 9
        spacing: 10

        Text {
          Layout.fillWidth: true
          text: root.resyncArmed
            ? "¿Confirmas ejecutar --resync? Reconstruirá el estado base entre Drive y tu carpeta."
            : "La última sincronización falló. Si bisync perdió el estado, puedes recuperarlo con --resync."
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 11
          wrapMode: Text.WordWrap
        }

        Button {
          visible: !root.resyncArmed
          text: "Recuperar (--resync)"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: {
            root.resyncArmed = true
            resyncTimeout.restart()
          }
          background: Rectangle {
            radius: 6
            color: Theme.surfaceDeep
            border.width: 1
            border.color: Theme.red
          }
          contentItem: Text {
            text: parent.text
            color: Theme.red
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          visible: root.resyncArmed
          text: "Confirmar"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          font.bold: true
          onClicked: {
            root.resyncArmed = false
            resyncTimeout.stop()
            Drive.syncAccount(root.account.id, "resync")
          }
          background: Rectangle {
            radius: 6
            color: Theme.red
          }
          contentItem: Text {
            text: parent.text
            color: "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          visible: root.resyncArmed
          text: "Cancelar"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: {
            root.resyncArmed = false
            resyncTimeout.stop()
          }
          background: Rectangle {
            radius: 6
            color: Theme.surfaceDeep
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }

    // Storage quota card
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: quotaCol.implicitHeight + 22
      radius: 10
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: quotaCol
        anchors.fill: parent
        anchors.margins: 11
        spacing: 6

        RowLayout {
          Layout.fillWidth: true

          Text {
            text: "Almacenamiento de Google Drive"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.bold: true
            Layout.fillWidth: true
          }

          Text {
            text: root.account && root.account.quotaTotal > 0
              ? (Drive.formatBytes(root.account.quotaUsed) + " / " + Drive.formatBytes(root.account.quotaTotal))
              : "Consultando…"
            color: Theme.muted
            font.family: Theme.monoFamily
            font.pixelSize: 11
          }

          Text {
            text: "󰑐"
            color: quotaRefMouse.containsMouse ? Theme.accent : Theme.muted
            font.family: Theme.monoFamily
            font.pixelSize: 13
            MouseArea {
              id: quotaRefMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (root.account) Drive.refreshQuota(root.account.id)
            }
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: 5
          radius: 2.5
          color: Theme.surfaceDeep

          Rectangle {
            readonly property real ratio: root.account && root.account.quotaTotal > 0
              ? Math.max(0, Math.min(1, root.account.quotaUsed / root.account.quotaTotal))
              : 0
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            radius: 2.5
            color: ratio > 0.9 ? Theme.red : Theme.accent
            width: root.account && root.account.quotaUsed > 0 ? Math.max(6, Math.round(parent.width * ratio)) : 0
          }
        }
      }
    }

    // Mode & automation card
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: settingsCol.implicitHeight + 24
      radius: 10
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: settingsCol
        anchors.fill: parent
        anchors.margins: 12
        spacing: 12

        RowLayout {
          Layout.fillWidth: true
          spacing: 10

          Text {
            text: "Modo de operación"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.bold: true
            Layout.fillWidth: true
          }

          RowLayout {
            spacing: 6

            Rectangle {
              height: 28
              width: 126
              radius: 6
              readonly property bool active: root.account && root.account.mode === "bisync"
              color: active ? Theme.surfaceHover : Theme.surfaceDeep
              border.width: 1
              border.color: active ? Theme.accent : Theme.border

              Text {
                anchors.centerIn: parent
                text: "Copia local (Bisync)"
                color: parent.active ? Theme.accent : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: parent.active
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.requestModeSwitch("bisync")
              }
            }

            Rectangle {
              height: 28
              width: 126
              radius: 6
              readonly property bool active: root.account && root.account.mode === "mount"
              color: active ? Theme.surfaceHover : Theme.surfaceDeep
              border.width: 1
              border.color: active ? Theme.accent : Theme.border

              Text {
                anchors.centerIn: parent
                text: "En la nube (Mount)"
                color: parent.active ? Theme.accent : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: parent.active
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.requestModeSwitch("mount")
              }
            }
          }
        }

        // Cloud mode performance notice
        Rectangle {
          visible: root.account && root.account.mode === "mount"
          Layout.fillWidth: true
          implicitHeight: cloudWarnRow.implicitHeight + 14
          radius: 7
          color: Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.12)
          border.width: 1
          border.color: Theme.yellow

          RowLayout {
            id: cloudWarnRow
            anchors.fill: parent
            anchors.margins: 7
            spacing: 8

            Text {
              text: "󰀪"
              color: Theme.yellow
              font.family: Theme.monoFamily
              font.pixelSize: 14
              Layout.alignment: Qt.AlignTop
            }
            Text {
              Layout.fillWidth: true
              text: "Modo nube activo: los archivos se descargan al abrirlos. Evita abrir bóvedas de Obsidian o carpetas con muchos archivos pequeños desde aquí si buscas fluidez instantánea; para eso usa Copia local (Bisync)."
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        // Schedule row (bisync)
        ColumnLayout {
          visible: root.account && root.account.mode === "bisync"
          Layout.fillWidth: true
          spacing: 8

          RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
              text: "Sincronización automática"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 12
              Layout.fillWidth: true
            }

            Repeater {
              model: [
                { label: "Manual", auto: false, mins: 5 },
                { label: "5m", auto: true, mins: 5 },
                { label: "15m", auto: true, mins: 15 },
                { label: "30m", auto: true, mins: 30 },
                { label: "60m", auto: true, mins: 60 }
              ]

              Rectangle {
                required property var modelData
                readonly property bool active: root.account
                  && !root.showCustomSchedule
                  && ((!modelData.auto && !root.account.autoEnabled)
                      || (modelData.auto && root.account.autoEnabled && root.account.intervalMinutes === modelData.mins))

                height: 26
                width: scTxt.implicitWidth + 16
                radius: 6
                color: active ? Theme.surfaceHover : Theme.surfaceDeep
                border.width: 1
                border.color: active ? Theme.accent : Theme.border

                Text {
                  id: scTxt
                  anchors.centerIn: parent
                  text: modelData.label
                  color: active ? Theme.accent : Theme.foreground
                  font.family: Theme.fontFamily
                  font.pixelSize: 11
                  font.bold: active
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.showCustomSchedule = false
                    if (root.account) Drive.updateAccountSchedule(root.account.id, modelData.auto, modelData.mins)
                  }
                }
              }
            }

            Rectangle {
              readonly property bool active: root.showCustomSchedule || root.accountHasCustomInterval
              height: 26
              width: scCustomTxt.implicitWidth + 16
              radius: 6
              color: active ? Theme.surfaceHover : Theme.surfaceDeep
              border.width: 1
              border.color: active ? Theme.accent : Theme.border

              Text {
                id: scCustomTxt
                anchors.centerIn: parent
                text: root.accountHasCustomInterval ? (root.formatIntervalLabel(root.account.intervalMinutes) + " ✎") : "Personalizado"
                color: active ? Theme.accent : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: active
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.showCustomSchedule = !root.showCustomSchedule
                  if (root.showCustomSchedule && root.account) {
                    root.customScheduleHours = String(Math.floor(root.account.intervalMinutes / 60))
                    root.customScheduleMinutes = String(root.account.intervalMinutes % 60)
                    detCustomMinField.forceActiveFocus()
                  }
                }
              }
            }
          }

          RowLayout {
            visible: root.showCustomSchedule
            Layout.fillWidth: true
            spacing: 6

            readonly property int totalMins: root.parsedCustomScheduleMinutes()
            readonly property bool validTotal: totalMins >= 5 && totalMins <= 1440

            Item { Layout.fillWidth: true }

            Text {
              text: "Cada"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
            }

            TextField {
              id: detCustomHourField
              Layout.preferredWidth: 50
              Layout.preferredHeight: 28
              implicitHeight: 28
              topPadding: 0
              bottomPadding: 0
              horizontalAlignment: TextInput.AlignHCenter
              verticalAlignment: TextInput.AlignVCenter
              text: root.customScheduleHours
              inputMethodHints: Qt.ImhDigitsOnly
              validator: IntValidator { bottom: 0; top: 24 }
              onTextEdited: root.customScheduleHours = text
              onAccepted: root.applyCustomSchedule()
              color: Theme.foreground
              font.family: Theme.monoFamily
              font.pixelSize: 12
              background: Rectangle {
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: detCustomHourField.activeFocus ? Theme.accent : Theme.border
              }
            }

            Text {
              text: "h"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
            }

            TextField {
              id: detCustomMinField
              Layout.preferredWidth: 50
              Layout.preferredHeight: 28
              implicitHeight: 28
              topPadding: 0
              bottomPadding: 0
              horizontalAlignment: TextInput.AlignHCenter
              verticalAlignment: TextInput.AlignVCenter
              text: root.customScheduleMinutes
              inputMethodHints: Qt.ImhDigitsOnly
              validator: IntValidator { bottom: 0; top: 59 }
              onTextEdited: root.customScheduleMinutes = text
              onAccepted: root.applyCustomSchedule()
              color: Theme.foreground
              font.family: Theme.monoFamily
              font.pixelSize: 12
              background: Rectangle {
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: detCustomMinField.activeFocus ? Theme.accent : Theme.border
              }
            }

            Text {
              text: "min"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
            }

            Text {
              text: parent.validTotal ? "(5m – 24h)" : "Rango: 5m – 24h"
              color: parent.validTotal ? Theme.muted : Theme.yellow
              font.family: Theme.fontFamily
              font.pixelSize: 10
            }

            Button {
              Layout.preferredHeight: 28
              text: "Aplicar"
              enabled: parent.validTotal
              font.family: Theme.fontFamily
              font.pixelSize: 11
              onClicked: root.applyCustomSchedule()
              background: Rectangle {
                radius: 6
                color: parent.enabled ? Theme.accent : Theme.surfaceDeep
                opacity: parent.enabled ? 1.0 : 0.45
              }
              contentItem: Text {
                text: parent.text
                color: Theme.darkMode ? Theme.surfaceDeep : "#ffffff"
                font: parent.font
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
              }
            }
          }
        }

        // Auto-mount row (mount mode)
        RowLayout {
          visible: root.account && root.account.mode === "mount"
          Layout.fillWidth: true

          Text {
            text: "Montar automáticamente al iniciar sesión"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 12
            Layout.fillWidth: true
          }

          Switch {
            checked: root.account ? root.account.autoEnabled : false
            onToggled: if (root.account) Drive.updateAccountSchedule(root.account.id, checked, root.account.intervalMinutes)
          }
        }

        // Google Drive API credentials row
        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
              text: "API de Google Drive"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 12
            }

            Text {
              Layout.fillWidth: true
              text: root.account && root.account.hasCustomApi
                ? "Usando tu API propia de Google Cloud (cuota dedicada y mejor velocidad)"
                : "Usando la API global de rclone (cuota compartida; se recomienda crear tu propia API)"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 10
              wrapMode: Text.WordWrap
            }
          }

          Button {
            text: root.account && root.account.hasCustomApi ? "Cambiar API" : "Configurar API propia"
            enabled: root.account && !root.account.busy
            font.family: Theme.fontFamily
            font.pixelSize: 11
            onClicked: root.openApiDialog()
            background: Rectangle {
              radius: 6
              color: parent.hovered ? Theme.surfaceHover : Theme.surfaceDeep
              border.width: 1
              border.color: root.account && root.account.hasCustomApi ? Theme.border : Theme.accent
            }
            contentItem: Text {
              text: parent.text
              color: root.account && root.account.hasCustomApi ? Theme.foreground : Theme.accent
              font: parent.font
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
            }
          }
        }

        // Optional excludes toggle (bisync)
        ColumnLayout {
          visible: root.account && root.account.mode === "bisync"
          Layout.fillWidth: true
          spacing: 6

          Text {
            text: (root.showExcludes ? "▾ " : "▸ ") + "Patrones excluidos (.git, node_modules, workspace.json, etc.)"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: 11
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.showExcludes = !root.showExcludes
            }
          }

          ColumnLayout {
            visible: root.showExcludes
            Layout.fillWidth: true
            spacing: 6

            TextArea {
              id: excludesArea
              Layout.fillWidth: true
              Layout.preferredHeight: 96
              text: root.account ? root.account.excludesText : ""
              color: Theme.foreground
              font.family: Theme.monoFamily
              font.pixelSize: 11
              background: Rectangle {
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: excludesArea.activeFocus ? Theme.accent : Theme.border
              }
            }

            Button {
              text: "Guardar exclusiones"
              font.family: Theme.fontFamily
              font.pixelSize: 11
              onClicked: if (root.account) Drive.updateAccountExcludes(root.account.id, excludesArea.text)
              background: Rectangle {
                radius: 6
                color: parent.hovered ? Theme.surfaceHover : Theme.surfaceDeep
                border.width: 1
                border.color: Theme.border
              }
              contentItem: Text {
                text: parent.text
                color: Theme.foreground
                font: parent.font
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
              }
            }
          }
        }
      }
    }

    // Live activity log card
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: Math.max(96, logCol.implicitHeight + 22)
      radius: 10
      color: Theme.surfaceDeep
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: logCol
        anchors.fill: parent
        anchors.margins: 11
        spacing: 4

        Text {
          text: "REGISTRO DE ACTIVIDAD"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 10
          font.bold: true
          font.letterSpacing: 1.0
        }

        Text {
          visible: !root.account || root.account.logLines.length === 0
          text: "Sin actividad reciente en esta sesión."
          color: Theme.muted
          font.family: Theme.monoFamily
          font.pixelSize: 11
        }

        Repeater {
          model: root.account ? root.account.logLines : []

          Text {
            required property string modelData
            Layout.fillWidth: true
            text: modelData
            color: Theme.foreground
            font.family: Theme.monoFamily
            font.pixelSize: 11
            elide: Text.ElideRight
          }
        }
      }
    }

    // Subtle remove account row
    RowLayout {
      Layout.fillWidth: true

      Item { Layout.fillWidth: true }

      Button {
        visible: !root.removeArmed
        text: "Desvincular cuenta"
        font.family: Theme.fontFamily
        font.pixelSize: 11
        onClicked: {
          root.removeArmed = true
          removeTimeout.restart()
        }
        background: Rectangle {
          radius: 6
          color: parent.hovered ? Theme.surface : "transparent"
          border.width: 1
          border.color: Theme.border
        }
        contentItem: Text {
          text: parent.text
          color: Theme.muted
          font: parent.font
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }

      RowLayout {
        visible: root.removeArmed
        spacing: 6

        Text {
          text: "¿Desvincular de OmaGDrive? (conserva tus archivos locales)"
          color: Theme.red
          font.family: Theme.fontFamily
          font.pixelSize: 11
        }

        Button {
          text: "Sí, desvincular"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: {
            root.removeArmed = false
            removeTimeout.stop()
            Drive.removeAccount(root.account.id, false)
          }
          background: Rectangle {
            radius: 6
            color: Theme.red
          }
          contentItem: Text {
            text: parent.text
            color: "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          text: "Cancelar"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: {
            root.removeArmed = false
            removeTimeout.stop()
          }
          background: Rectangle {
            radius: 6
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }
  }

  // Safe account/folder rename dialog
  Dialog {
    id: renameDialog
    modal: true
    anchors.centerIn: Overlay.overlay
    width: 440
    padding: 18

    background: Rectangle {
      radius: 12
      color: Theme.background
      border.width: 1
      border.color: Theme.border
    }

    contentItem: ColumnLayout {
      spacing: 12

      Text {
        text: "Renombrar carpeta de la cuenta"
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: 15
        font.bold: true
      }

      Text {
        Layout.fillWidth: true
        text: "OmaGDrive renombrará la carpeta en disco, actualizará el servicio automático y reconstruirá el índice de forma segura sin volver a descargar tus archivos."
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }

      TextField {
        Layout.fillWidth: true
        text: root.renameInput
        placeholderText: root.account && root.account.email !== "" ? root.account.email : "Nuevo nombre de carpeta"
        onTextChanged: root.renameInput = text
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: 12
        background: Rectangle {
          radius: 6
          color: Theme.surfaceDeep
          border.width: 1
          border.color: parent.activeFocus ? Theme.accent : Theme.border
        }
      }

      Button {
        visible: root.account && root.account.email !== "" && root.renameInput !== root.account.email
        text: "Usar correo (" + (root.account ? root.account.email : "") + ")"
        font.family: Theme.fontFamily
        font.pixelSize: 11
        onClicked: root.renameInput = root.account.email
        background: Rectangle {
          radius: 6
          color: parent.hovered ? Theme.surfaceHover : Theme.surface
          border.width: 1
          border.color: Theme.border
        }
        contentItem: Text {
          text: parent.text
          color: Theme.accent
          font: parent.font
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }

      Text {
        visible: root.renameError !== ""
        Layout.fillWidth: true
        text: root.renameError
        color: Theme.red
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }

      RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }

        Button {
          text: "Cancelar"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          onClicked: renameDialog.close()
          background: Rectangle {
            radius: 6
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          text: "Guardar nombre"
          enabled: root.renameInput.trim() !== ""
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: true
          onClicked: {
            if (!root.account) return
            var err = Drive.renameAccount(root.account.id, root.renameInput, true)
            if (err !== "") root.renameError = err
            else renameDialog.close()
          }
          background: Rectangle {
            radius: 6
            color: parent.enabled ? Theme.accent : Theme.surface
          }
          contentItem: Text {
            text: parent.text
            color: Theme.darkMode ? Theme.surfaceDeep : "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }
  }

  // Safe mode-switch confirmation dialog
  Dialog {
    id: modeSwitchDialog
    modal: true
    anchors.centerIn: Overlay.overlay
    width: 470
    padding: 18

    background: Rectangle {
      radius: 12
      color: Theme.background
      border.width: 1
      border.color: Theme.border
    }

    contentItem: ColumnLayout {
      spacing: 12

      Text {
        Layout.fillWidth: true
        text: root.pendingTargetMode === "bisync"
          ? "Cambiar a Copia local (Bisync)"
          : "Cambiar a Modo nube (Bajo demanda)"
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: 15
        font.bold: true
      }

      Text {
        Layout.fillWidth: true
        text: root.pendingTargetMode === "bisync"
          ? "Para proteger tus datos, OmaGDrive ejecutará estos pasos en orden:\n\n"
            + "1. Cerrar archivos abiertos en la unidad montada.\n"
            + "2. Subir cualquier cambio pendiente de caché hacia Google Drive y desmontar.\n"
            + "3. Iniciar la sincronización inicial (--resync) para descargar tu copia local."
          : "Para proteger tus datos, OmaGDrive ejecutará estos pasos en orden:\n\n"
            + "1. Cerrar archivos abiertos en la carpeta local.\n"
            + "2. Ejecutar una sincronización final hacia Google Drive (si falla, se cancela todo y nada se borra).\n"
            + "3. Liberar la copia local ya respaldada y montar la unidad bajo demanda."
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: 12
        wrapMode: Text.WordWrap
      }

      Rectangle {
        visible: root.detectedOpenApps.length > 0
        Layout.fillWidth: true
        implicitHeight: openAppsTxt.implicitHeight + 14
        radius: 6
        color: Qt.rgba(Theme.orange.r, Theme.orange.g, Theme.orange.b, 0.14)
        border.width: 1
        border.color: Theme.orange

        Text {
          id: openAppsTxt
          anchors.fill: parent
          anchors.margins: 7
          text: "Procesos con archivos abiertos detectados: " + root.detectedOpenApps.join(", ") + ". Se les enviará señal de cierre seguro antes de continuar."
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 11
          wrapMode: Text.WordWrap
        }
      }

      Rectangle {
        visible: root.pendingTargetMode === "mount"
        Layout.fillWidth: true
        implicitHeight: mWarnTxt.implicitHeight + 14
        radius: 6
        color: Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.12)
        border.width: 1
        border.color: Theme.yellow

        Text {
          id: mWarnTxt
          anchors.fill: parent
          anchors.margins: 7
          text: "Recuerda: el modo nube descarga archivos bajo demanda y puede sentirse lento con bóvedas de Obsidian o carpetas con muchos archivos pequeños."
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 11
          wrapMode: Text.WordWrap
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }

        Button {
          text: "Cancelar"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          onClicked: modeSwitchDialog.close()
          background: Rectangle {
            radius: 6
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          text: "Continuar con seguridad"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: true
          onClicked: {
            var target = root.pendingTargetMode
            modeSwitchDialog.close()
            if (root.account) Drive.switchAccountModeSafe(root.account.id, target, true)
          }
          background: Rectangle {
            radius: 6
            color: Theme.accent
          }
          contentItem: Text {
            text: parent.text
            color: Theme.darkMode ? Theme.surfaceDeep : "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }
  }

  // Custom Google Drive API credentials dialog for existing accounts
  Dialog {
    id: apiCredsDialog
    modal: true
    anchors.centerIn: Overlay.overlay
    width: 490
    padding: 18

    background: Rectangle {
      radius: 12
      color: Theme.background
      border.width: 1
      border.color: Theme.border
    }

    contentItem: ColumnLayout {
      spacing: 12

      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
          Layout.fillWidth: true
          text: "API propia de Google Drive"
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 15
          font.bold: true
        }

        Button {
          text: "¿Cómo crearla? (Guía)"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: detailApiGuide.open()
          background: Rectangle {
            radius: 6
            color: parent.hovered ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: Theme.accent
          }
          contentItem: Text {
            text: parent.text
            color: Theme.accent
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }

      Text {
        Layout.fillWidth: true
        text: "Al guardar, se abrirá tu navegador solo para renovar el permiso de Google Drive con tu credencial. Tus archivos locales y tu historial de sincronización se conservan intactos."
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }

      Button {
        visible: Drive.hasSavedCustomApi && root.apiClientIdInput.trim() === ""
        text: "Reutilizar API propia ya guardada en otra cuenta"
        font.family: Theme.fontFamily
        font.pixelSize: 11
        onClicked: {
          var saved = Drive.firstSavedCustomApi()
          if (saved.clientId) {
            root.apiClientIdInput = saved.clientId
            root.apiClientSecretInput = saved.clientSecret
          }
        }
        background: Rectangle {
          radius: 6
          color: parent.hovered ? Theme.surfaceHover : Theme.surface
          border.width: 1
          border.color: Theme.green
        }
        contentItem: Text {
          text: parent.text
          color: Theme.green
          font: parent.font
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }

      TextField {
        id: detCidField
        Layout.fillWidth: true
        text: root.apiClientIdInput
        placeholderText: "Client ID (ej. 123456789-xxxx.apps.googleusercontent.com)"
        onTextChanged: root.apiClientIdInput = text
        color: Theme.foreground
        font.family: Theme.monoFamily
        font.pixelSize: 11
        background: Rectangle {
          radius: 6
          color: Theme.surfaceDeep
          border.width: 1
          border.color: detCidField.activeFocus ? Theme.accent : Theme.border
        }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 6

        TextField {
          id: detSecField
          Layout.fillWidth: true
          text: root.apiClientSecretInput
          placeholderText: "Client Secret (ej. GOCSPX-...)"
          echoMode: root.apiShowSecret ? TextInput.Normal : TextInput.Password
          onTextChanged: root.apiClientSecretInput = text
          color: Theme.foreground
          font.family: Theme.monoFamily
          font.pixelSize: 11
          background: Rectangle {
            radius: 6
            color: Theme.surfaceDeep
            border.width: 1
            border.color: detSecField.activeFocus ? Theme.accent : Theme.border
          }
        }

        Button {
          text: root.apiShowSecret ? "Ocultar" : "Ver"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: root.apiShowSecret = !root.apiShowSecret
          background: Rectangle {
            radius: 6
            color: parent.hovered ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.muted
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }

      Text {
        visible: root.apiDialogPairIncomplete
        Layout.fillWidth: true
        text: "Completa tanto el Client ID como el Client Secret, o deja ambos vacíos para volver a la API global de rclone."
        color: Theme.yellow
        font.family: Theme.fontFamily
        font.pixelSize: 10
        wrapMode: Text.WordWrap
      }

      Text {
        visible: Drive.oauthRunning && Drive.oauthStatus !== ""
        Layout.fillWidth: true
        text: Drive.oauthStatus
        color: Theme.accent
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }

      Text {
        visible: root.apiDialogError !== ""
        Layout.fillWidth: true
        text: root.apiDialogError
        color: Theme.red
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Button {
          visible: root.account && root.account.hasCustomApi && !Drive.oauthRunning
          text: "Volver a API global"
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: {
            root.apiClientIdInput = ""
            root.apiClientSecretInput = ""
            root.apiDialogError = ""
            if (root.account) Drive.startUpdateRemoteApi(root.account.id, "", "")
          }
          background: Rectangle {
            radius: 6
            color: parent.hovered ? Theme.surface : "transparent"
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.muted
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Item { Layout.fillWidth: true }

        Button {
          text: "Cancelar"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          onClicked: {
            Drive.cancelOAuth()
            apiCredsDialog.close()
          }
          background: Rectangle {
            radius: 6
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
          }
          contentItem: Text {
            text: parent.text
            color: Theme.foreground
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }

        Button {
          text: Drive.oauthRunning ? "Esperando navegador…" : "Guardar y autorizar"
          enabled: !Drive.oauthRunning && !root.apiDialogPairIncomplete && root.apiClientIdInput.trim() !== ""
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: true
          onClicked: {
            if (!root.account) return
            root.apiDialogError = ""
            Drive.startUpdateRemoteApi(root.account.id, root.apiClientIdInput, root.apiClientSecretInput)
          }
          background: Rectangle {
            radius: 6
            color: parent.enabled ? Theme.accent : Theme.surface
            opacity: parent.enabled ? 1.0 : 0.45
          }
          contentItem: Text {
            text: parent.text
            color: Theme.darkMode ? Theme.surfaceDeep : "#ffffff"
            font: parent.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
          }
        }
      }
    }
  }

  ApiGuideDialog {
    id: detailApiGuide
  }
}
