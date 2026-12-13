import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Dialog {
  id: dlg
  modal: true
  anchors.centerIn: parent
  width: 530
  padding: 18

  property string accName: ""
  property string detectedEmail: ""
  property string selectedRemote: ""
  property string mode: "bisync"
  property int intervalMinutes: 15
  property bool autoEnabled: true
  property string baseLocation: "" // empty = $HOME (always creates <base>/OmaGDrive/<name>)
  property string authMethod: "custom_api" // "custom_api" | "quick"
  property string customClientId: ""
  property string customClientSecret: ""
  property bool showClientSecret: false
  readonly property bool customApiReady: customClientId.trim() !== "" && customClientSecret.trim() !== ""
  property string errorText: ""

  function openFresh() {
    accName = ""
    detectedEmail = ""
    selectedRemote = ""
    mode = "bisync"
    intervalMinutes = 15
    autoEnabled = true
    baseLocation = ""
    showClientSecret = false
    errorText = ""
    Drive.refreshEnvironment()
    authMethod = "custom_api"
    if (Drive.hasSavedCustomApi) {
      var saved = Drive.firstSavedCustomApi()
      customClientId = saved.clientId ? saved.clientId : ""
      customClientSecret = saved.clientSecret ? saved.clientSecret : ""
    } else {
      customClientId = ""
      customClientSecret = ""
    }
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
    spacing: 12

    Text {
      text: "Agregar otra cuenta de Google Drive"
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: 15
      font.bold: true
    }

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
        text: "Cambiar disco…"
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

    // Existing remote chips if any
    Flow {
      Layout.fillWidth: true
      visible: Drive.existingRemotes.length > 0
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
            text: modelData
            color: chosen ? Theme.accent : Theme.foreground
            font.family: Theme.monoFamily
            font.pixelSize: 11
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: dlg.selectedRemote = modelData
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

    RowLayout {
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
    title: "Elige el disco o carpeta base (se creará /OmaGDrive dentro)"
    onAccepted: {
      var local = Drive.urlToLocalPath(selectedFolder)
      if (local !== "") dlg.baseLocation = local
    }
  }
}
