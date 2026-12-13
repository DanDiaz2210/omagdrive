import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
  id: win
  visible: true
  width: 880
  height: 620
  minimumWidth: 720
  minimumHeight: 500
  title: "OmaGDrive"
  color: Theme.background

  readonly property var selectedAccount: {
    var list = Drive.accounts
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === Drive.selectedAccountId) return list[i]
    }
    return list.length > 0 ? list[0] : null
  }

  // First-run guided setup when no accounts are configured yet
  OnboardingView {
    anchors.fill: parent
    visible: Drive.accountCount === 0
  }

  // Main multi-account minimalist workspace
  RowLayout {
    anchors.fill: parent
    spacing: 0
    visible: Drive.accountCount > 0

    // Left sidebar
    Rectangle {
      Layout.preferredWidth: 232
      Layout.fillHeight: true
      color: Theme.surfaceDeep

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        // App brand & unified root folder shortcut
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 3

          RowLayout {
            spacing: 9
            LogoMark {
              width: 24
              height: 24
            }
            Text {
              text: "OmaGDrive"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 16
              font.bold: true
            }
          }

          Rectangle {
            Layout.fillWidth: true
            height: 26
            radius: 6
            color: rootFolderMouse.containsMouse ? Theme.surfaceHover : "transparent"

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 6
              anchors.rightMargin: 6
              spacing: 6

              Text {
                text: "󰉋"
                color: Theme.muted
                font.family: Theme.monoFamily
                font.pixelSize: 12
              }
              Text {
                Layout.fillWidth: true
                text: "~/OmaGDrive"
                color: Theme.muted
                font.family: Theme.monoFamily
                font.pixelSize: 11
                elide: Text.ElideMiddle
              }
            }

            MouseArea {
              id: rootFolderMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: Drive.openRootFolder()
            }
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: 1
          color: Theme.border
          opacity: 0.55
        }

        Text {
          text: "CUENTAS"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 10
          font.bold: true
          font.letterSpacing: 1.1
        }

        // Accounts list
        ListView {
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          spacing: 6
          model: Drive.accounts

          delegate: Rectangle {
            required property var modelData
            readonly property bool selected: modelData.id === Drive.selectedAccountId

            width: ListView.view.width
            height: modelData.email !== "" ? 62 : 54
            radius: 8
            color: selected
              ? Theme.surfaceHover
              : (itemMouse.containsMouse ? Theme.surface : "transparent")
            border.width: selected ? 1 : 0
            border.color: Theme.accent

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 10
              anchors.rightMargin: 10
              spacing: 9

              // Status dot
              Rectangle {
                width: 8
                height: 8
                radius: 4
                color: modelData.busy
                  ? Theme.accent
                  : ((modelData.lastStatus === "error" || modelData.folderMissing)
                    ? Theme.red
                    : (modelData.mode === "mount"
                      ? (modelData.mounted ? Theme.green : Theme.muted)
                      : (modelData.lastStatus === "ok" ? Theme.green : Theme.muted)))
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                  Layout.fillWidth: true
                  text: modelData.name
                  color: Theme.foreground
                  font.family: Theme.fontFamily
                  font.pixelSize: 13
                  font.bold: selected
                  elide: Text.ElideRight
                }

                Text {
                  visible: modelData.email !== ""
                  Layout.fillWidth: true
                  text: modelData.email
                  color: Theme.muted
                  font.family: Theme.monoFamily
                  font.pixelSize: 10
                  elide: Text.ElideRight
                }

                Text {
                  Layout.fillWidth: true
                  text: modelData.folderMissing
                    ? "Carpeta renombrada / faltante"
                    : (modelData.mode === "mount"
                      ? (modelData.mounted ? "Nube · Montado" : "Nube · Desmontado")
                      : (modelData.busy ? "Sincronizando…" : "Copia local"))
                  color: modelData.folderMissing ? Theme.yellow : Theme.muted
                  font.family: Theme.fontFamily
                  font.pixelSize: 11
                  elide: Text.ElideRight
                }
              }
            }

            MouseArea {
              id: itemMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: Drive.selectedAccountId = modelData.id
            }
          }
        }

        // Add another account button
        Rectangle {
          Layout.fillWidth: true
          height: 36
          radius: 8
          color: addAccMouse.pressed
            ? Theme.surfaceHover
            : (addAccMouse.containsMouse ? Theme.surface : "transparent")
          border.width: 1
          border.color: Theme.border

          RowLayout {
            anchors.centerIn: parent
            spacing: 6

            Text {
              text: "+"
              color: Theme.accent
              font.family: Theme.monoFamily
              font.pixelSize: 15
              font.bold: true
            }
            Text {
              text: "Agregar cuenta"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 12
              font.bold: true
            }
          }

          MouseArea {
            id: addAccMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: addDialog.openFresh()
          }
        }
      }
    }

    // Divider
    Rectangle {
      Layout.preferredWidth: 1
      Layout.fillHeight: true
      color: Theme.border
      opacity: 0.6
    }

    // Right account detail workspace
    AccountDetailView {
      Layout.fillWidth: true
      Layout.fillHeight: true
      account: win.selectedAccount
    }
  }

  AddAccountDialog {
    id: addDialog
  }
}
