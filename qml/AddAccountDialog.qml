import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Dialog {
  id: dlg
  modal: true
  anchors.centerIn: Overlay.overlay
  width: 540
  height: Math.min(dlgHeaderCol.implicitHeight + dlgBodyCol.implicitHeight + dlgFooterRow.implicitHeight + 68,
                   Overlay.overlay ? Overlay.overlay.height - 28 : 590)
  padding: 18

  property string accName: ""
  property string detectedEmail: ""
  property string selectedRemote: ""
  property string mode: "bisync"
  property int intervalMinutes: 15
  property bool autoEnabled: true
  property bool customIntervalOpen: false
  property string customHoursText: "0"
  property string customMinutesText: "15"
  readonly property bool isCustomInterval: autoEnabled && intervalMinutes !== 5 && intervalMinutes !== 15 && intervalMinutes !== 30 && intervalMinutes !== 60
  property string baseLocation: "" // empty = $HOME (always creates <base>/OmaGDrive/<name>)
  property string authMethod: "custom_api" // "custom_api" | "quick"
  property string customClientId: ""
  property string customClientSecret: ""
  property bool showClientSecret: false
  readonly property bool customApiReady: customClientId.trim() !== "" && customClientSecret.trim() !== ""
  property string errorText: ""

  function formatIntervalLabel(mins) {
    var h = Math.floor(mins / 60)
    var m = mins % 60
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

  function applyCustomInterval(closeEditor) {
    var total = parsedCustomMinutes()
    if (total >= 5 && total <= 1440) {
      autoEnabled = true
      intervalMinutes = total
      if (closeEditor) customIntervalOpen = false
    }
  }

  function remoteDisplayLabel(rem) {
    var list = Drive.accounts
    for (var i = 0; i < list.length; i++) {
      if (list[i].remote === rem) {
        if (list[i].email && list[i].email !== "") return list[i].email
        if (list[i].name && list[i].name !== "") return list[i].name
      }
    }
    return rem
  }

  function openFresh() {
    accName = ""
    detectedEmail = ""
    selectedRemote = ""
    mode = "bisync"
    intervalMinutes = 15
    autoEnabled = true
    customIntervalOpen = false
    customHoursText = "0"
    customMinutesText = "15"
    baseLocation = ""
    showClientSecret = false
    errorText = ""
    Drive.refreshEnvironment()
    authMethod = "custom_api"
    customClientId = ""
    customClientSecret = ""
    open()
  }

  onSelectedRemoteChanged: {
    detectedEmail = ""
    if (selectedRemote !== "") Drive.lookupRemoteEmail(selectedRemote)
  }

  Connections {
    target: Drive
    function onOauthFinished(ok, rem, msg) {
      if (!dlg.visible) return
      if (ok) {
        dlg.selectedRemote = rem
        dlg.errorText = ""
      } else {
        dlg.errorText = msg
      }
    }
    function onRemoteEmailResolved(rem, email) {
      if (!dlg.visible) return
      if (rem === dlg.selectedRemote) {
        dlg.detectedEmail = email
        if (dlg.accName.trim() === "") dlg.accName = email
      }
    }
  }

  background: Rectangle {
    radius: 12
    color: Theme.background
    border.width: 1
    border.color: Theme.border
  }

  contentItem: ColumnLayout {
    spacing: 10

    ColumnLayout {
      id: dlgHeaderCol
      Layout.fillWidth: true
      spacing: 4

      Text {
        text: "Agregar otra cuenta de Google Drive"
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: 15
        font.bold: true
      }
    }

    ScrollView {
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      contentWidth: availableWidth

      ColumnLayout {
        id: dlgBodyCol
        width: parent.width - 4
        spacing: 10

    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      Text {
        Layout.fillWidth: true
        text: Drive.resolveAccountPath(dlg.baseLocation, dlg.accName)
        color: Theme.muted
        font.family: Theme.monoFamily
        font.pixelSize: 11
        elide: Text.ElideMiddle
      }

      Button {
        text: "Cambiar ubicación…"
        font.family: Theme.fontFamily
        font.pixelSize: 10
        leftPadding: 8
        rightPadding: 8
        topPadding: 3
        bottomPadding: 3
        onClicked: dlgFolderDialog.open()
        background: Rectangle {
          radius: 5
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

    // Account name
    TextField {
      Layout.fillWidth: true
      text: dlg.accName
      placeholderText: dlg.detectedEmail !== "" ? dlg.detectedEmail : "Nombre de la carpeta (ej. Trabajo o tu correo)"
      onTextChanged: dlg.accName = text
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

    Text {
      visible: dlg.detectedEmail !== ""
      Layout.fillWidth: true
      text: "Cuenta Google detectada: " + dlg.detectedEmail
      color: Theme.accent
      font.family: Theme.monoFamily
      font.pixelSize: 10
      elide: Text.ElideRight
    }

    // Reuse already-connected Google account (or existing rclone remote)
    ColumnLayout {
      Layout.fillWidth: true
      visible: Drive.existingRemotes.length > 0
      spacing: 6

      Text {
        text: "O reutilizar una cuenta ya conectada:"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: 11
      }

      Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
          model: Drive.existingRemotes

          Rectangle {
            required property string modelData
            readonly property bool chosen: dlg.selectedRemote === modelData
            height: 26
            width: rChipTxt.implicitWidth + 16
            radius: 6
            color: chosen ? Theme.surfaceHover : Theme.surfaceDeep
            border.width: 1
            border.color: chosen ? Theme.accent : Theme.border

            Text {
              id: rChipTxt
              anchors.centerIn: parent
              text: dlg.remoteDisplayLabel(modelData)
              color: chosen ? Theme.accent : Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 11
              font.bold: chosen
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (dlg.selectedRemote === modelData) {
                  if (dlg.accName === dlg.detectedEmail) dlg.accName = ""
                  dlg.selectedRemote = ""
                  dlg.detectedEmail = ""
                } else {
                  dlg.selectedRemote = modelData
                }
              }
            }
          }
        }
      }
    }

    // Choose login method: Quick vs Custom Google Drive API
    Text {
      text: "Elige cómo quieres iniciar sesión:"
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: 11
    }

    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      Rectangle {
        Layout.fillWidth: true
        implicitHeight: Math.max(dlgQuickCol.implicitHeight, dlgApiOptCol.implicitHeight) + 16
        radius: 8
        color: dlg.authMethod === "custom_api" ? Theme.surfaceHover : Theme.surfaceDeep
        border.width: dlg.authMethod === "custom_api" ? 1.5 : 1
        border.color: dlg.authMethod === "custom_api" ? Theme.accent : Theme.border

        ColumnLayout {
          id: dlgApiOptCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: 8
          spacing: 3

          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Rectangle {
              width: 11
              height: 11
              radius: 5.5
              color: "transparent"
              border.width: 1.5
              border.color: dlg.authMethod === "custom_api" ? Theme.accent : Theme.muted
              Rectangle {
                anchors.centerIn: parent
                width: 5
                height: 5
                radius: 2.5
                visible: dlg.authMethod === "custom_api"
                color: Theme.accent
              }
            }
            Text {
              Layout.fillWidth: true
              text: "API propia · Recomendado"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 11
              font.bold: true
            }
          }

          Text {
            Layout.fillWidth: true
            text: "Tu Client ID de Google Cloud (gratis y cuota dedicada)."
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: 10
            wrapMode: Text.WordWrap
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: dlg.authMethod = "custom_api"
        }
      }

      Rectangle {
        Layout.fillWidth: true
        implicitHeight: Math.max(dlgQuickCol.implicitHeight, dlgApiOptCol.implicitHeight) + 16
        radius: 8
        color: dlg.authMethod === "quick" ? Theme.surfaceHover : Theme.surfaceDeep
        border.width: dlg.authMethod === "quick" ? 1.5 : 1
        border.color: dlg.authMethod === "quick" ? Theme.accent : Theme.border

        ColumnLayout {
          id: dlgQuickCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: 8
          spacing: 3

          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Rectangle {
              width: 11
              height: 11
              radius: 5.5
              color: "transparent"
              border.width: 1.5
              border.color: dlg.authMethod === "quick" ? Theme.accent : Theme.muted
              Rectangle {
                anchors.centerIn: parent
                width: 5
                height: 5
                radius: 2.5
                visible: dlg.authMethod === "quick"
                color: Theme.accent
              }
            }
            Text {
              Layout.fillWidth: true
              text: "Correo y contraseña · Limitado"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 11
              font.bold: true
            }
          }

          Text {
            Layout.fillWidth: true
            text: "Limitado: usa el límite global de rclone desde tu navegador."
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: 10
            wrapMode: Text.WordWrap
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: dlg.authMethod = "quick"
        }
      }
    }

    // Custom Google Drive API credentials box
    Rectangle {
      visible: dlg.authMethod === "custom_api"
      Layout.fillWidth: true
      implicitHeight: dlgApiCol.implicitHeight + 14
      radius: 8
      color: Theme.surfaceDeep
      border.width: 1
      border.color: dlg.customApiReady ? Theme.green : Theme.border

      ColumnLayout {
        id: dlgApiCol
        anchors.fill: parent
        anchors.margins: 7
        spacing: 6

        RowLayout {
          Layout.fillWidth: true
          spacing: 6

          Text {
            Layout.fillWidth: true
            text: "Credenciales de Google Cloud"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.bold: true
          }

          Button {
            visible: Drive.hasSavedCustomApi && !dlg.customApiReady
            text: "Reutilizar API"
            font.family: Theme.fontFamily
            font.pixelSize: 10
            leftPadding: 7
            rightPadding: 7
            topPadding: 2
            bottomPadding: 2
            onClicked: {
              var saved = Drive.firstSavedCustomApi()
              if (saved.clientId) {
                dlg.customClientId = saved.clientId
                dlg.customClientSecret = saved.clientSecret
              }
            }
            background: Rectangle {
              radius: 5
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

          Button {
            text: "¿Cómo crearla?"
            font.family: Theme.fontFamily
            font.pixelSize: 10
            leftPadding: 7
            rightPadding: 7
            topPadding: 2
            bottomPadding: 2
            onClicked: addApiGuide.open()
            background: Rectangle {
              radius: 5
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

        TextField {
          id: dlgCidField
          Layout.fillWidth: true
          text: dlg.customClientId
          placeholderText: "Client ID (.apps.googleusercontent.com)"
          onTextChanged: dlg.customClientId = text
          color: Theme.foreground
          font.family: Theme.monoFamily
          font.pixelSize: 11
          background: Rectangle {
            radius: 6
            color: Theme.surface
            border.width: 1
            border.color: dlgCidField.activeFocus ? Theme.accent : Theme.border
          }
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 6

          TextField {
            id: dlgSecField
            Layout.fillWidth: true
            text: dlg.customClientSecret
            placeholderText: "Client Secret (GOCSPX-...)"
            echoMode: dlg.showClientSecret ? TextInput.Normal : TextInput.Password
            onTextChanged: dlg.customClientSecret = text
            color: Theme.foreground
            font.family: Theme.monoFamily
            font.pixelSize: 11
            background: Rectangle {
              radius: 6
              color: Theme.surface
              border.width: 1
              border.color: dlgSecField.activeFocus ? Theme.accent : Theme.border
            }
          }

          Button {
            text: dlg.showClientSecret ? "Ocultar" : "Ver"
            font.family: Theme.fontFamily
            font.pixelSize: 10
            onClicked: dlg.showClientSecret = !dlg.showClientSecret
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
      }
    }

    // Connect new account OAuth button
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      Button {
        Layout.fillWidth: true
        text: Drive.oauthRunning
          ? "Esperando autorización en el navegador…"
          : (dlg.authMethod === "custom_api"
            ? "Conectar cuenta con API propia"
            : "Conectar cuenta en el navegador")
        enabled: !Drive.oauthRunning && (dlg.authMethod === "quick" || dlg.customApiReady)
        font.family: Theme.fontFamily
        font.pixelSize: 12
        font.bold: true
        topPadding: 8
        bottomPadding: 8
        onClicked: {
          if (dlg.authMethod === "custom_api") {
            Drive.startOAuthConnect("", dlg.customClientId, dlg.customClientSecret)
          } else {
            Drive.startOAuthConnect("", "", "")
          }
        }
        background: Rectangle {
          radius: 7
          color: parent.hovered ? Theme.surfaceHover : Theme.surface
          border.width: 1
          border.color: Theme.accent
          opacity: parent.enabled ? 1.0 : 0.45
        }
        contentItem: Text {
          text: parent.text
          color: Theme.accent
          font: parent.font
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }

      Button {
        visible: Drive.oauthRunning
        text: "Cancelar"
        font.family: Theme.fontFamily
        font.pixelSize: 11
        topPadding: 8
        bottomPadding: 8
        onClicked: Drive.cancelOAuth()
        background: Rectangle {
          radius: 7
          color: Theme.surface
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
      visible: Drive.oauthStatus !== ""
      Layout.fillWidth: true
      text: Drive.oauthStatus
      color: Theme.accent
      font.family: Theme.fontFamily
      font.pixelSize: 11
      wrapMode: Text.WordWrap
    }

    // Mode choice
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      Rectangle {
        Layout.fillWidth: true
        height: 36
        radius: 6
        color: dlg.mode === "bisync" ? Theme.surfaceHover : Theme.surfaceDeep
        border.width: 1
        border.color: dlg.mode === "bisync" ? Theme.accent : Theme.border
        Text {
          anchors.centerIn: parent
          text: "Copia local (Bisync)"
          color: dlg.mode === "bisync" ? Theme.accent : Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: dlg.mode === "bisync"
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: dlg.mode = "bisync"
        }
      }

      Rectangle {
        Layout.fillWidth: true
        height: 36
        radius: 6
        color: dlg.mode === "mount" ? Theme.surfaceHover : Theme.surfaceDeep
        border.width: 1
        border.color: dlg.mode === "mount" ? Theme.accent : Theme.border
        Text {
          anchors.centerIn: parent
          text: "En la nube (Bajo demanda)"
          color: dlg.mode === "mount" ? Theme.accent : Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 12
          font.bold: dlg.mode === "mount"
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: dlg.mode = "mount"
        }
      }
    }

    // Frequency selector (bisync mode)
    ColumnLayout {
      visible: dlg.mode === "bisync"
      Layout.fillWidth: true
      spacing: 7

      Flow {
        Layout.fillWidth: true
        spacing: 6

        Text {
          height: 26
          verticalAlignment: Text.AlignVCenter
          text: "Frecuencia:"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 11
        }

        Repeater {
          model: [
            { label: "5m", auto: true, mins: 5 },
            { label: "15m", auto: true, mins: 15 },
            { label: "30m", auto: true, mins: 30 },
            { label: "60m", auto: true, mins: 60 },
            { label: "Manual", auto: false, mins: 15 }
          ]

          Rectangle {
            required property var modelData
            readonly property bool active: (!modelData.auto && !dlg.autoEnabled)
              || (modelData.auto && dlg.autoEnabled && !dlg.customIntervalOpen && dlg.intervalMinutes === modelData.mins)

            height: 26
            width: dlgFreqLbl.implicitWidth + 16
            radius: 6
            color: active ? Theme.surfaceHover : Theme.surfaceDeep
            border.width: 1
            border.color: active ? Theme.accent : Theme.border

            Text {
              id: dlgFreqLbl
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
                dlg.customIntervalOpen = false
                dlg.autoEnabled = modelData.auto
                dlg.intervalMinutes = modelData.mins
              }
            }
          }
        }

        Rectangle {
          readonly property bool active: dlg.customIntervalOpen || dlg.isCustomInterval
          height: 26
          width: dlgCustomFreqLbl.implicitWidth + 16
          radius: 6
          color: active ? Theme.surfaceHover : Theme.surfaceDeep
          border.width: 1
          border.color: active ? Theme.accent : Theme.border

          Text {
            id: dlgCustomFreqLbl
            anchors.centerIn: parent
            text: dlg.isCustomInterval ? (dlg.formatIntervalLabel(dlg.intervalMinutes) + " ✎") : "Personalizado"
            color: active ? Theme.accent : Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.bold: active
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              dlg.customIntervalOpen = !dlg.customIntervalOpen
              if (dlg.customIntervalOpen) {
                dlg.customHoursText = String(Math.floor(dlg.intervalMinutes / 60))
                dlg.customMinutesText = String(dlg.intervalMinutes % 60)
                dlgCustomMinField.forceActiveFocus()
              }
            }
          }
        }
      }

      RowLayout {
        visible: dlg.customIntervalOpen
        Layout.fillWidth: true
        spacing: 6

        readonly property int totalMins: dlg.parsedCustomMinutes()
        readonly property bool validTotal: totalMins >= 5 && totalMins <= 1440

        Text {
          text: "Cada"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 11
        }

        TextField {
          id: dlgCustomHourField
          Layout.preferredWidth: 48
          Layout.preferredHeight: 28
          implicitHeight: 28
          topPadding: 0
          bottomPadding: 0
          horizontalAlignment: TextInput.AlignHCenter
          verticalAlignment: TextInput.AlignVCenter
          text: dlg.customHoursText
          inputMethodHints: Qt.ImhDigitsOnly
          validator: IntValidator { bottom: 0; top: 24 }
          onTextEdited: {
            dlg.customHoursText = text
            dlg.applyCustomInterval(false)
          }
          onAccepted: dlg.applyCustomInterval(true)
          color: Theme.foreground
          font.family: Theme.monoFamily
          font.pixelSize: 12
          background: Rectangle {
            radius: 6
            color: Theme.surfaceDeep
            border.width: 1
            border.color: dlgCustomHourField.activeFocus ? Theme.accent : Theme.border
          }
        }

        Text {
          text: "h"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 11
        }

        TextField {
          id: dlgCustomMinField
          Layout.preferredWidth: 48
          Layout.preferredHeight: 28
          implicitHeight: 28
          topPadding: 0
          bottomPadding: 0
          horizontalAlignment: TextInput.AlignHCenter
          verticalAlignment: TextInput.AlignVCenter
          text: dlg.customMinutesText
          inputMethodHints: Qt.ImhDigitsOnly
          validator: IntValidator { bottom: 0; top: 59 }
          onTextEdited: {
            dlg.customMinutesText = text
            dlg.applyCustomInterval(false)
          }
          onAccepted: dlg.applyCustomInterval(true)
          color: Theme.foreground
          font.family: Theme.monoFamily
          font.pixelSize: 12
          background: Rectangle {
            radius: 6
            color: Theme.surfaceDeep
            border.width: 1
            border.color: dlgCustomMinField.activeFocus ? Theme.accent : Theme.border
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
          text: "Listo"
          enabled: parent.validTotal
          font.family: Theme.fontFamily
          font.pixelSize: 11
          onClicked: dlg.applyCustomInterval(true)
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

    // Cloud warning
    Rectangle {
      visible: dlg.mode === "mount"
      Layout.fillWidth: true
      implicitHeight: dWarnTxt.implicitHeight + 14
      radius: 6
      color: Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.12)
      border.width: 1
      border.color: Theme.yellow

      Text {
        id: dWarnTxt
        anchors.fill: parent
        anchors.margins: 7
        text: "Aviso: el modo nube descarga cada archivo al abrirlo y puede ser lento con bóvedas de Obsidian o carpetas con muchos archivos pequeños."
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }
    }

      Text {
        visible: dlg.errorText !== ""
        Layout.fillWidth: true
        text: dlg.errorText
        color: Theme.red
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.WordWrap
      }
      }
    }

    RowLayout {
      id: dlgFooterRow
      Layout.fillWidth: true
      Item { Layout.fillWidth: true }

      Button {
        text: "Cancelar"
        font.family: Theme.fontFamily
        font.pixelSize: 12
        onClicked: {
          Drive.cancelOAuth()
          dlg.close()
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
        text: "Agregar cuenta"
        enabled: dlg.selectedRemote !== "" && dlg.accName.trim() !== "" && (dlg.mode !== "mount" || Drive.hasFuse3)
        font.family: Theme.fontFamily
        font.pixelSize: 12
        font.bold: true
        onClicked: {
          var dest = Drive.resolveAccountPath(dlg.baseLocation, dlg.accName)
          Drive.addAccount(dlg.accName, dlg.selectedRemote, dlg.mode, dlg.intervalMinutes, dlg.autoEnabled, dest, true, dlg.detectedEmail)
          dlg.close()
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

  ApiGuideDialog {
    id: addApiGuide
  }

  FolderDialog {
    id: dlgFolderDialog
    title: "Elige la ubicación base (se creará /OmaGDrive dentro)"
    onAccepted: {
      var local = Drive.urlToLocalPath(selectedFolder)
      if (local !== "") dlg.baseLocation = local
    }
  }
}
