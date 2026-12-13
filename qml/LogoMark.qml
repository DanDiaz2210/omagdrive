import QtQuick

Canvas {
  id: logo
  property color frameColor: Theme.green
  property color glyphColor: Theme.foreground

  implicitWidth: 24
  implicitHeight: 24
  width: implicitWidth
  height: implicitHeight

  onFrameColorChanged: requestPaint()
  onGlyphColorChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var s = Math.min(width, height) / 64.0
    ctx.scale(s, s)

    // Omarchy-style architectural notched square frame
    ctx.strokeStyle = frameColor
    ctx.lineWidth = 5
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

    // Geometric chamfered G centered inside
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
