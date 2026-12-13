import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
  id: dlg
  modal: true
  anchors.centerIn: parent
  width: 500
  padding: 18

  property string accName: ""
  property string detectedEmail: ""
  property string remoteName: "gdrive-trabajo"
  property string selectedRemote: ""
  property string mode: "bisync"
  property int intervalMinutes: 15
  property bool autoEnabled: true
  property string errorText: ""

  function openFresh() {
    accName = ""
    detectedEmail = ""
    remoteName = "gdrive-" + (Drive.accountCount + 1)
    selectedRemote = ""
    mode = "bisync"
    intervalMinutes = 15
    autoEnabled = true
    errorText = ""
    Drive.refreshEnvironment()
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

    Text {
      Layout.fillWidth: true
      text: "Se creará su propia subcarpeta en " + Drive.suggestedLocalPath(dlg.accName)
      color: Theme.muted
      font.family: Theme.monoFamily
      font.pixelSize: 11
      elide: Text.ElideMiddle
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

    // Connect new account OAuth
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      TextField {
        Layout.preferredWidth: 150
        text: dlg.remoteName
        placeholderText: "Nombre remoto"
        onTextChanged: dlg.remoteName = text
        color: Theme.foreground
        font.family: Theme.monoFamily
        font.pixelSize: 12
        background: Rectangle {
          radius: 6
          color: Theme.surfaceDeep
          border.width: 1
          border.color: parent.activeFocus ? Theme.accent : Theme.border
        }
      }

      Button {
        Layout.fillWidth: true
        text: Drive.oauthRunning ? "Esperando navegador…" : "Conectar nueva cuenta (OAuth)"
        enabled: !Drive.oauthRunning
        font.family: Theme.fontFamily
        font.pixelSize: 12
        onClicked: Drive.startOAuthConnect(dlg.remoteName)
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
          Drive.addAccount(dlg.accName, dlg.selectedRemote, dlg.mode, dlg.intervalMinutes, dlg.autoEnabled, "", true, dlg.detectedEmail)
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
}
