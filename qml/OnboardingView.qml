import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ScrollView {
  id: root
  clip: true
  contentWidth: availableWidth

  property string selectedRemote: Drive.existingRemotes.length > 0 ? Drive.existingRemotes[0] : ""
  property string detectedEmail: ""
  property string accountName: ""
  property string selectedMode: "bisync" // "bisync" | "mount"
  property int selectedInterval: 5
  property bool autoSyncEnabled: true
  property bool customIntervalOpen: false
  property string customHoursText: "0"
  property string customMinutesText: "10"
  readonly property bool isCustomInterval: autoSyncEnabled && selectedInterval !== 5 && selectedInterval !== 15 && selectedInterval !== 30 && selectedInterval !== 60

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
      autoSyncEnabled = true
      selectedInterval = total
      if (closeEditor) customIntervalOpen = false
    }
  }
  property string baseLocation: "" // empty = $HOME (always creates <base>/OmaGDrive/<name>)
  property string authMethod: "custom_api" // "custom_api" | "quick"
  property string customClientId: ""
  property string customClientSecret: ""
  property bool showClientSecret: false
  readonly property bool customApiReady: customClientId.trim() !== "" && customClientSecret.trim() !== ""
  property string errorMessage: ""

  Component.onCompleted: {
    if (selectedRemote !== "") Drive.lookupRemoteEmail(selectedRemote)
  }

  onSelectedRemoteChanged: {
    detectedEmail = ""
    if (selectedRemote !== "") Drive.lookupRemoteEmail(selectedRemote)
  }

  Connections {
    target: Drive
    function onEnvironmentChanged() {
      if (root.selectedRemote === "" && Drive.existingRemotes.length > 0) {
        root.selectedRemote = Drive.existingRemotes[0]
      }
    }
    function onOauthFinished(ok, remoteName, message) {
      if (ok) {
        root.selectedRemote = remoteName
        root.errorMessage = ""
      } else {
        root.errorMessage = message
      }
    }
    function onRemoteEmailResolved(remoteName, email) {
      if (remoteName === root.selectedRemote) {
        root.detectedEmail = email
        if (root.accountName.trim() === "") root.accountName = email
      }
    }
  }

  ColumnLayout {
    width: Math.min(640, root.availableWidth - 48)
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    anchors.topMargin: 28
    anchors.bottomMargin: 28
    spacing: 16

    // Header
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 4

      RowLayout {
        spacing: 12
        LogoMark {
          width: 32
          height: 32
        }
        Text {
          text: "Bienvenido a OmaGDrive"
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 22
          font.bold: true
        }
      }

      Text {
        Layout.fillWidth: true
        text: "Configura tu primera cuenta de Google Drive dentro de ~/OmaGDrive. Después podrás agregar más cuentas cuando quieras."
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: 13
        wrapMode: Text.WordWrap
      }
    }

    // Step 1: Dependencies card
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: depsCol.implicitHeight + 24
      radius: 10
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: depsCol
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
          Layout.fillWidth: true
          Text {
            text: "1. Dependencias del sistema"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.bold: true
            Layout.fillWidth: true
          }

          Button {
            text: "Reverificar"
            font.family: Theme.fontFamily
            font.pixelSize: 11
            onClicked: Drive.refreshEnvironment()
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

        RowLayout {
          spacing: 16

          Text {
            text: (Drive.hasRclone ? "✓ " : "✗ ") + "rclone" + (Drive.rcloneVersion !== "" ? (" (" + Drive.rcloneVersion + ")") : "")
            color: Drive.hasRclone ? Theme.green : Theme.red
            font.family: Theme.monoFamily
            font.pixelSize: 12
          }

          Text {
            text: (Drive.hasFuse3 ? "✓ " : "○ ") + "fuse3 (solo modo nube)"
            color: Drive.hasFuse3 ? Theme.green : Theme.muted
            font.family: Theme.monoFamily
            font.pixelSize: 12
          }
        }

        Button {
          visible: !Drive.hasRclone || (root.selectedMode === "mount" && !Drive.hasFuse3)
          text: "Instalar dependencias faltantes (pacman)"
          font.family: Theme.fontFamily
          font.pixelSize: 12
          onClicked: Drive.installDependencies()
          background: Rectangle {
            radius: 6
            color: parent.hovered ? Theme.surfaceHover : Theme.surfaceDeep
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
    }

    // Step 2: Connect Google Drive account
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: connCol.implicitHeight + 24
      radius: 10
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: connCol
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        Text {
          text: "2. Conecta tu cuenta de Google Drive"
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 13
          font.bold: true
        }

        // Existing remotes selector (if user already has rclone configured)
        ColumnLayout {
          Layout.fillWidth: true
          visible: Drive.existingRemotes.length > 0
          spacing: 6

          Text {
            text: "Remotos detectados en rclone (puedes usar uno existente):"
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
                readonly property bool chosen: root.selectedRemote === modelData
                height: 28
                width: remTxt.implicitWidth + 20
                radius: 6
                color: chosen ? Theme.surfaceHover : Theme.surfaceDeep
                border.width: 1
                border.color: chosen ? Theme.accent : Theme.border

                Text {
                  id: remTxt
                  anchors.centerIn: parent
                  text: modelData
                  color: chosen ? Theme.accent : Theme.foreground
                  font.family: Theme.monoFamily
                  font.pixelSize: 12
                  font.bold: chosen
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (root.selectedRemote === modelData) {
                      if (root.accountName === root.detectedEmail) root.accountName = ""
                      root.selectedRemote = ""
                      root.detectedEmail = ""
                    } else {
                      root.selectedRemote = modelData
                    }
                  }
                }
              }
            }
          }
        }

        // Choose login method: Quick (1-click) vs Custom Google Drive API (Recommended)
        Text {
          text: "Elige cómo quieres iniciar sesión:"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 11
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 10

          // Option 1: Custom Google Drive API (Recommended & default)
          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: Math.max(authQuickCol.implicitHeight, authApiCol.implicitHeight) + 20
            radius: 8
            color: root.authMethod === "custom_api" ? Theme.surfaceHover : Theme.surfaceDeep
            border.width: root.authMethod === "custom_api" ? 1.5 : 1
            border.color: root.authMethod === "custom_api" ? Theme.accent : Theme.border

            ColumnLayout {
              id: authApiCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: 10
              spacing: 4

              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                  width: 12
                  height: 12
                  radius: 6
                  color: "transparent"
                  border.width: 1.5
                  border.color: root.authMethod === "custom_api" ? Theme.accent : Theme.muted

                  Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    visible: root.authMethod === "custom_api"
                    color: Theme.accent
                  }
                }

                Text {
                  Layout.fillWidth: true
                  text: "API propia de Google · Recomendado"
                  color: Theme.foreground
                  font.family: Theme.fontFamily
                  font.pixelSize: 12
                  font.bold: true
                  elide: Text.ElideRight
                }
              }

              Text {
                Layout.fillWidth: true
                text: "Usa tu propio Client ID de Google Cloud (gratis). Mejor velocidad y cuota dedicada sin límites compartidos."
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                wrapMode: Text.WordWrap
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.authMethod = "custom_api"
            }
          }

          // Option 2: Direct Google login (limited global rclone quota)
          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: Math.max(authQuickCol.implicitHeight, authApiCol.implicitHeight) + 20
            radius: 8
            color: root.authMethod === "quick" ? Theme.surfaceHover : Theme.surfaceDeep
            border.width: root.authMethod === "quick" ? 1.5 : 1
            border.color: root.authMethod === "quick" ? Theme.accent : Theme.border

            ColumnLayout {
              id: authQuickCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: 10
              spacing: 4

              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                  width: 12
                  height: 12
                  radius: 6
                  color: "transparent"
                  border.width: 1.5
                  border.color: root.authMethod === "quick" ? Theme.accent : Theme.muted

                  Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    visible: root.authMethod === "quick"
                    color: Theme.accent
                  }
                }

                Text {
                  Layout.fillWidth: true
                  text: "Correo y contraseña · Limitado"
                  color: Theme.foreground
                  font.family: Theme.fontFamily
                  font.pixelSize: 12
                  font.bold: true
                  elide: Text.ElideRight
                }
              }

              Text {
                Layout.fillWidth: true
                text: "Limitado: usa el límite global de rclone. Inicia sesión en tu cuenta de Google desde tu navegador."
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                wrapMode: Text.WordWrap
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.authMethod = "quick"
            }
          }
        }

        // Credentials inputs when Custom Google Drive API is chosen
        Rectangle {
          visible: root.authMethod === "custom_api"
          Layout.fillWidth: true
          implicitHeight: apiCardCol.implicitHeight + 18
          radius: 8
          color: Theme.surfaceDeep
          border.width: 1
          border.color: root.customApiReady ? Theme.green : Theme.border

          ColumnLayout {
            id: apiCardCol
            anchors.fill: parent
            anchors.margins: 9
            spacing: 7

            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              Text {
                Layout.fillWidth: true
                text: "Credenciales de Google Cloud (App de escritorio)"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: true
              }

              Button {
                visible: Drive.hasSavedCustomApi && !root.customApiReady
                text: "Reutilizar API guardada"
                font.family: Theme.fontFamily
                font.pixelSize: 10
                leftPadding: 8
                rightPadding: 8
                topPadding: 3
                bottomPadding: 3
                onClicked: {
                  var saved = Drive.firstSavedCustomApi()
                  if (saved.clientId) {
                    root.customClientId = saved.clientId
                    root.customClientSecret = saved.clientSecret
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
                text: "¿Cómo crearla? (Guía)"
                font.family: Theme.fontFamily
                font.pixelSize: 10
                leftPadding: 8
                rightPadding: 8
                topPadding: 3
                bottomPadding: 3
                onClicked: onboardingApiGuide.open()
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
              id: onbCidField
              Layout.fillWidth: true
              text: root.customClientId
              placeholderText: "Client ID (ej. 123456789-xxxx.apps.googleusercontent.com)"
              onTextChanged: root.customClientId = text
              color: Theme.foreground
              font.family: Theme.monoFamily
              font.pixelSize: 11
              background: Rectangle {
                radius: 6
                color: Theme.surface
                border.width: 1
                border.color: onbCidField.activeFocus ? Theme.accent : Theme.border
              }
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 6

              TextField {
                id: onbSecField
                Layout.fillWidth: true
                text: root.customClientSecret
                placeholderText: "Client Secret (ej. GOCSPX-...)"
                echoMode: root.showClientSecret ? TextInput.Normal : TextInput.Password
                onTextChanged: root.customClientSecret = text
                color: Theme.foreground
                font.family: Theme.monoFamily
                font.pixelSize: 11
                background: Rectangle {
                  radius: 6
                  color: Theme.surface
                  border.width: 1
                  border.color: onbSecField.activeFocus ? Theme.accent : Theme.border
                }
              }

              Button {
                text: root.showClientSecret ? "Ocultar" : "Ver"
                font.family: Theme.fontFamily
                font.pixelSize: 10
                onClicked: root.showClientSecret = !root.showClientSecret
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

        // Connect button for the chosen login method
        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          Button {
            Layout.fillWidth: true
            text: Drive.oauthRunning
              ? "Esperando autorización en el navegador…"
              : (root.authMethod === "custom_api"
                ? "Conectar cuenta con API propia"
                : "Conectar cuenta en el navegador")
            enabled: Drive.hasRclone && !Drive.oauthRunning && (root.authMethod === "quick" || root.customApiReady)
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.bold: true
            topPadding: 9
            bottomPadding: 9
            onClicked: {
              if (root.authMethod === "custom_api") {
                Drive.startOAuthConnect("", root.customClientId, root.customClientSecret)
              } else {
                Drive.startOAuthConnect("", "", "")
              }
            }
            background: Rectangle {
              radius: 7
              color: parent.hovered ? Theme.surfaceHover : Theme.surfaceDeep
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
            topPadding: 9
            bottomPadding: 9
            onClicked: Drive.cancelOAuth()
            background: Rectangle {
              radius: 7
              color: Theme.surfaceDeep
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

        // Account label & destination folder
        RowLayout {
          id: folderRow
          Layout.fillWidth: true
          spacing: 10
          readonly property int fieldHeight: 34

          ColumnLayout {
            Layout.preferredWidth: 205
            Layout.alignment: Qt.AlignTop
            spacing: 4
            RowLayout {
              Layout.fillWidth: true
              Text {
                text: "Nombre de la carpeta (requerido)"
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                Layout.fillWidth: true
              }
            }
            TextField {
              id: accNameField
              Layout.fillWidth: true
              Layout.preferredHeight: folderRow.fieldHeight
              implicitHeight: folderRow.fieldHeight
              topPadding: 0
              bottomPadding: 0
              leftPadding: 10
              rightPadding: 10
              verticalAlignment: TextInput.AlignVCenter
              text: root.accountName
              placeholderText: root.detectedEmail !== "" ? root.detectedEmail : "Ej. Personal, Trabajo o tu correo"
              onTextChanged: root.accountName = text
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 12
              background: Rectangle {
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: accNameField.activeFocus ? Theme.accent : Theme.border
              }
            }
            Text {
              visible: root.detectedEmail !== ""
              text: "Cuenta Google: " + root.detectedEmail
              color: Theme.accent
              font.family: Theme.monoFamily
              font.pixelSize: 10
              elide: Text.ElideRight
              Layout.fillWidth: true
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: 4
            RowLayout {
              Layout.fillWidth: true
              spacing: 6
              Text {
                Layout.fillWidth: true
                text: "Carpeta en tu equipo (siempre dentro de OmaGDrive)"
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                elide: Text.ElideRight
              }
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: 6

              Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: folderRow.fieldHeight
                implicitHeight: folderRow.fieldHeight
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: Theme.border

                Text {
                  anchors.fill: parent
                  anchors.leftMargin: 10
                  anchors.rightMargin: 10
                  verticalAlignment: Text.AlignVCenter
                  text: Drive.resolveAccountPath(root.baseLocation, root.accountName)
                  color: Theme.muted
                  font.family: Theme.monoFamily
                  font.pixelSize: 11
                  elide: Text.ElideMiddle
                }
              }

              Button {
                Layout.preferredHeight: folderRow.fieldHeight
                implicitHeight: folderRow.fieldHeight
                topPadding: 0
                bottomPadding: 0
                leftPadding: 10
                rightPadding: 10
                text: "Cambiar ubicación…"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                onClicked: onbFolderDialog.open()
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
    }

    // Step 3: Mode selection + Obsidian/small-files warning
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: modeCol.implicitHeight + 24
      radius: 10
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: modeCol
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        Text {
          text: "3. ¿Cómo quieres usar tus archivos?"
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 13
          font.bold: true
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 10

          // Option A: Local Bisync
          Rectangle {
            Layout.fillWidth: true
            implicitHeight: optACol.implicitHeight + 20
            radius: 8
            color: root.selectedMode === "bisync" ? Theme.surfaceHover : Theme.surfaceDeep
            border.width: 1.5
            border.color: root.selectedMode === "bisync" ? Theme.accent : Theme.border

            ColumnLayout {
              id: optACol
              anchors.fill: parent
              anchors.margins: 10
              spacing: 4

              Text {
                text: "Copia local (Bisync) · Recomendado"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Text {
                Layout.fillWidth: true
                text: "Guarda copia local rápida y sincroniza en ambos sentidos. Ideal para Obsidian, trabajo offline y acceso instantáneo."
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                wrapMode: Text.WordWrap
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.selectedMode = "bisync"
            }
          }

          // Option B: Cloud Mount
          Rectangle {
            Layout.fillWidth: true
            implicitHeight: optBCol.implicitHeight + 20
            radius: 8
            color: root.selectedMode === "mount" ? Theme.surfaceHover : Theme.surfaceDeep
            border.width: 1.5
            border.color: root.selectedMode === "mount" ? Theme.accent : Theme.border

            ColumnLayout {
              id: optBCol
              anchors.fill: parent
              anchors.margins: 10
              spacing: 4

              Text {
                text: "En la nube (Bajo demanda)"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Text {
                Layout.fillWidth: true
                text: "Monta Drive dentro de ~/OmaGDrive y descarga cada archivo al dar doble clic. Ahorra espacio local."
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                wrapMode: Text.WordWrap
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.selectedMode = "mount"
            }
          }
        }

        // Clear performance warning when Cloud Mount is selected
        Rectangle {
          visible: root.selectedMode === "mount"
          Layout.fillWidth: true
          implicitHeight: warnRow.implicitHeight + 16
          radius: 8
          color: Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.12)
          border.width: 1
          border.color: Theme.yellow

          RowLayout {
            id: warnRow
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8

            Text {
              text: "󰀪"
              color: Theme.yellow
              font.family: Theme.monoFamily
              font.pixelSize: 16
              Layout.alignment: Qt.AlignTop
            }
            Text {
              Layout.fillWidth: true
              text: "Aviso: en modo nube cada archivo se descarga al abrirlo. Esto puede sentirse lento si usas carpetas con muchos archivos pequeños o lectura frecuente (como bóvedas de Obsidian o repositorios de código). Para ese uso te recomendamos Copia local (Bisync)."
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        // Frequency selector (for bisync mode)
        ColumnLayout {
          visible: root.selectedMode === "bisync"
          Layout.fillWidth: true
          spacing: 8

          Flow {
            Layout.fillWidth: true
            spacing: 8

            Text {
              height: 26
              verticalAlignment: Text.AlignVCenter
              text: "Frecuencia:"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 12
            }

            Repeater {
              model: [
                { label: "Manual", auto: false, mins: 5 },
                { label: "5 min", auto: true, mins: 5 },
                { label: "15 min", auto: true, mins: 15 },
                { label: "30 min", auto: true, mins: 30 },
                { label: "60 min", auto: true, mins: 60 }
              ]

              Rectangle {
                required property var modelData
                readonly property bool active: (!modelData.auto && !root.autoSyncEnabled)
                  || (modelData.auto && root.autoSyncEnabled && !root.customIntervalOpen && root.selectedInterval === modelData.mins)

                height: 26
                width: freqLbl.implicitWidth + 18
                radius: 6
                color: active ? Theme.surfaceHover : Theme.surfaceDeep
                border.width: 1
                border.color: active ? Theme.accent : Theme.border

                Text {
                  id: freqLbl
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
                    root.customIntervalOpen = false
                    root.autoSyncEnabled = modelData.auto
                    root.selectedInterval = modelData.mins
                  }
                }
              }
            }

            Rectangle {
              readonly property bool active: root.customIntervalOpen || root.isCustomInterval
              height: 26
              width: onbCustomFreqLbl.implicitWidth + 18
              radius: 6
              color: active ? Theme.surfaceHover : Theme.surfaceDeep
              border.width: 1
              border.color: active ? Theme.accent : Theme.border

              Text {
                id: onbCustomFreqLbl
                anchors.centerIn: parent
                text: root.isCustomInterval ? (root.formatIntervalLabel(root.selectedInterval) + " ✎") : "Personalizado"
                color: active ? Theme.accent : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: active
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.customIntervalOpen = !root.customIntervalOpen
                  if (root.customIntervalOpen) {
                    root.customHoursText = String(Math.floor(root.selectedInterval / 60))
                    root.customMinutesText = String(root.selectedInterval % 60)
                    onbCustomMinField.forceActiveFocus()
                  }
                }
              }
            }
          }

          RowLayout {
            visible: root.customIntervalOpen
            Layout.fillWidth: true
            spacing: 6

            readonly property int totalMins: root.parsedCustomMinutes()
            readonly property bool validTotal: totalMins >= 5 && totalMins <= 1440

            Text {
              text: "Cada"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
            }

            TextField {
              id: onbCustomHourField
              Layout.preferredWidth: 50
              Layout.preferredHeight: 28
              implicitHeight: 28
              topPadding: 0
              bottomPadding: 0
              horizontalAlignment: TextInput.AlignHCenter
              verticalAlignment: TextInput.AlignVCenter
              text: root.customHoursText
              inputMethodHints: Qt.ImhDigitsOnly
              validator: IntValidator { bottom: 0; top: 24 }
              onTextEdited: {
                root.customHoursText = text
                root.applyCustomInterval(false)
              }
              onAccepted: root.applyCustomInterval(true)
              color: Theme.foreground
              font.family: Theme.monoFamily
              font.pixelSize: 12
              background: Rectangle {
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: onbCustomHourField.activeFocus ? Theme.accent : Theme.border
              }
            }

            Text {
              text: "h"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
            }

            TextField {
              id: onbCustomMinField
              Layout.preferredWidth: 50
              Layout.preferredHeight: 28
              implicitHeight: 28
              topPadding: 0
              bottomPadding: 0
              horizontalAlignment: TextInput.AlignHCenter
              verticalAlignment: TextInput.AlignVCenter
              text: root.customMinutesText
              inputMethodHints: Qt.ImhDigitsOnly
              validator: IntValidator { bottom: 0; top: 59 }
              onTextEdited: {
                root.customMinutesText = text
                root.applyCustomInterval(false)
              }
              onAccepted: root.applyCustomInterval(true)
              color: Theme.foreground
              font.family: Theme.monoFamily
              font.pixelSize: 12
              background: Rectangle {
                radius: 6
                color: Theme.surfaceDeep
                border.width: 1
                border.color: onbCustomMinField.activeFocus ? Theme.accent : Theme.border
              }
            }

            Text {
              text: "min"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
            }

            Text {
              text: parent.validTotal ? "(mín. 5 min · máx. 24 h)" : "Rango: 5 min – 24 h"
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
              onClicked: root.applyCustomInterval(true)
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
      }
    }

    Text {
      visible: root.errorMessage !== ""
      Layout.fillWidth: true
      text: root.errorMessage
      color: Theme.red
      font.family: Theme.fontFamily
      font.pixelSize: 12
      wrapMode: Text.WordWrap
    }

    // Primary finish button
    RowLayout {
      Layout.fillWidth: true

      Item { Layout.fillWidth: true }

      Button {
        text: "Guardar y activar cuenta"
        enabled: Drive.hasRclone && root.selectedRemote !== "" && root.accountName.trim() !== "" && (root.selectedMode !== "mount" || Drive.hasFuse3)
        font.family: Theme.fontFamily
        font.pixelSize: 13
        font.bold: true
        leftPadding: 20
        rightPadding: 20
        topPadding: 10
        bottomPadding: 10
        onClicked: {
          if (root.selectedRemote === "") {
            root.errorMessage = "Primero conecta o selecciona una cuenta de Google Drive."
            return
          }
          if (root.accountName.trim() === "") {
            root.errorMessage = "Elige un nombre para la carpeta de esta cuenta."
            return
          }
          var dest = Drive.resolveAccountPath(root.baseLocation, root.accountName)
          Drive.addAccount(
            root.accountName,
            root.selectedRemote,
            root.selectedMode,
            root.selectedInterval,
            root.autoSyncEnabled,
            dest,
            true,
            root.detectedEmail
          )
        }
        background: Rectangle {
          radius: 8
          color: parent.enabled ? Theme.accent : Theme.surface
          opacity: parent.enabled ? (parent.hovered ? 0.9 : 1.0) : 0.45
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
    id: onboardingApiGuide
  }

  FolderDialog {
    id: onbFolderDialog
    title: "Elige la ubicación base (se creará /OmaGDrive dentro)"
    onAccepted: {
      var local = Drive.urlToLocalPath(selectedFolder)
      if (local !== "") root.baseLocation = local
    }
  }
}
