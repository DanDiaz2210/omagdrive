import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
  id: guideDlg
  modal: true
  anchors.centerIn: Overlay.overlay
  width: Math.min(620, Overlay.overlay ? Overlay.overlay.width - 48 : 620)
  height: Math.min(580, Overlay.overlay ? Overlay.overlay.height - 48 : 580)
  padding: 18

  background: Rectangle {
    radius: 12
    color: Theme.background
    border.width: 1
    border.color: Theme.border
  }

  contentItem: ColumnLayout {
    spacing: 12

    // Header
    RowLayout {
      Layout.fillWidth: true
      spacing: 10

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Text {
          text: "Crear tu API propia de Google Drive"
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: 16
          font.bold: true
        }

        Text {
          text: "Gratis · ~3 minutos · Evita el límite global compartido de rclone"
          color: Theme.accent
          font.family: Theme.fontFamily
          font.pixelSize: 11
          font.bold: true
        }
      }

      Button {
        text: "✕"
        font.family: Theme.monoFamily
        font.pixelSize: 12
        onClicked: guideDlg.close()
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

    ScrollView {
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      contentWidth: availableWidth

      ColumnLayout {
        width: parent.width - 6
        spacing: 10

        Text {
          Layout.fillWidth: true
          text: "Por defecto, rclone usa una clave compartida entre todos sus usuarios, lo que puede generar lentitud o errores de cuota en carpetas grandes. Con tu propio Client ID y Client Secret de Google Cloud tienes cuota dedicada para tus cuentas."
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 12
          wrapMode: Text.WordWrap
        }

        // Step 1
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: s1Col.implicitHeight + 18
          radius: 8
          color: Theme.surface
          border.width: 1
          border.color: Theme.border

          ColumnLayout {
            id: s1Col
            anchors.fill: parent
            anchors.margins: 9
            spacing: 6

            RowLayout {
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: "1. Crea un proyecto en Google Cloud"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Button {
                text: "Abrir Google Cloud ↗"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                onClicked: Qt.openUrlExternally("https://console.cloud.google.com/projectcreate")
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

            Text {
              Layout.fillWidth: true
              text: "Crea un proyecto nuevo (por ejemplo \"OmaGDrive\"), pulsa Crear y asegúrate de dejarlo seleccionado arriba."
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        // Step 2
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: s2Col.implicitHeight + 18
          radius: 8
          color: Theme.surface
          border.width: 1
          border.color: Theme.border

          ColumnLayout {
            id: s2Col
            anchors.fill: parent
            anchors.margins: 9
            spacing: 6

            RowLayout {
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: "2. Habilita Google Drive API"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Button {
                text: "Abrir Drive API ↗"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                onClicked: Qt.openUrlExternally("https://console.cloud.google.com/apis/library/drive.googleapis.com")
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

            Text {
              Layout.fillWidth: true
              text: "En la página de Google Drive API pulsa el botón azul \"Habilitar\" (Enable)."
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        // Step 3
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: s3Col.implicitHeight + 18
          radius: 8
          color: Theme.surface
          border.width: 1
          border.color: Theme.border

          ColumnLayout {
            id: s3Col
            anchors.fill: parent
            anchors.margins: 9
            spacing: 6

            RowLayout {
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: "3. Configura la pantalla de consentimiento (Google Auth Platform)"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Button {
                text: "Abrir Auth Platform ↗"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                onClicked: Qt.openUrlExternally("https://console.cloud.google.com/auth/overview")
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

            Text {
              Layout.fillWidth: true
              text: "Pulsa Comenzar (Get started): pon el nombre \"OmaGDrive\", tu correo, elige Público \"Externo\" (External), acepta y crea la configuración."
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        // Step 4 (Critical 7-day warning)
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: s4Col.implicitHeight + 18
          radius: 8
          color: Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.12)
          border.width: 1
          border.color: Theme.yellow

          ColumnLayout {
            id: s4Col
            anchors.fill: parent
            anchors.margins: 9
            spacing: 6

            RowLayout {
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: "4. Paso clave: pasa a \"En producción\" (evita que expire cada 7 días)"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Button {
                text: "Abrir Público ↗"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                onClicked: Qt.openUrlExternally("https://console.cloud.google.com/auth/audience")
                background: Rectangle {
                  radius: 6
                  color: parent.hovered ? Theme.surfaceHover : Theme.surfaceDeep
                  border.width: 1
                  border.color: Theme.yellow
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

            Text {
              Layout.fillWidth: true
              text: "En Google Auth Platform → Público (Audience), pulsa \"Publicar aplicación\" (Publish App). No necesitas enviarla a verificación de Google.\n\nAl conectar en el navegador, Google mostrará \"Google no ha verificado esta app\": haz clic en Configuración avanzada → Ir a OmaGDrive y acepta. Si la dejas en modo \"Prueba\" (Testing), Google cerrará la sesión cada 7 días."
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        // Step 5
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: s5Col.implicitHeight + 18
          radius: 8
          color: Theme.surface
          border.width: 1
          border.color: Theme.border

          ColumnLayout {
            id: s5Col
            anchors.fill: parent
            anchors.margins: 9
            spacing: 6

            RowLayout {
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: "5. Crea el Client ID y Client Secret"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Button {
                text: "Abrir Clientes ↗"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                onClicked: Qt.openUrlExternally("https://console.cloud.google.com/auth/clients")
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

            Text {
              Layout.fillWidth: true
              text: "Pulsa \"Crear cliente\" → Tipo de aplicación: \"App de escritorio\" (Desktop app) → Nombre \"OmaGDrive\" → Crear.\nCopia el ID de cliente (termina en .apps.googleusercontent.com) y el Secreto del cliente, y pégalos en OmaGDrive."
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }
          }
        }

        Text {
          Layout.fillWidth: true
          text: "Consejo: una misma credencial sirve para todas las cuentas de Google Drive que agregues en este equipo."
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: 11
          font.italic: true
          wrapMode: Text.WordWrap
        }
      }
    }

    RowLayout {
      Layout.fillWidth: true
      Item { Layout.fillWidth: true }

      Button {
        text: "Entendido"
        font.family: Theme.fontFamily
        font.pixelSize: 12
        font.bold: true
        leftPadding: 18
        rightPadding: 18
        topPadding: 7
        bottomPadding: 7
        onClicked: guideDlg.close()
        background: Rectangle {
          radius: 7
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
