import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "."

// "On this day" from DiscoDrive Photos: this day's photos from past years, on a loop.
// Data comes from helpers/discodrive-photos.py; it connects as a new DiscoDrive
// device (you approve a code in the browser).
Item {
  id: root

  KLang { id: lang }

  // ---- settings
  readonly property int slideSeconds: 7
  readonly property real aspect: 0.66        // frame height to width
  readonly property string helper: Quickshell.env("HOME") + "/.config/omarchy/plugins/kosmosoid.desktop-widgets/helpers/discodrive-photos.py"

  readonly property string title: lang.t("В этот день", "On this day")
  readonly property string detail: items.length > 0 ? (index + 1) + lang.t(" из ", " of ") + items.length : ""
  function titleClicked() { if (web !== "") center.openUrl(web) }

  implicitHeight: body.implicitHeight

  property string mode: "loading"   // loading | unpaired | pairing | ready | empty
  property var items: []
  property int index: 0
  property string web: ""
  property string error: ""
  property string pairCode: ""
  property string pairUrl: ""
  property string loadedDate: ""
  property double loadedAt: 0

  function todayIso() { var d = new Date(); return Qt.formatDate(d, "yyyy-MM-dd") }

  function run(args) {
    if (proc.running) return false
    proc.command = ["python3", "-I", helper].concat(args).concat(["--lang", lang.code])
    proc.running = true
    return true
  }
  function load(force) {
    if (mode === "pairing") return
    if (!force && loadedDate === todayIso() && Date.now() - loadedAt < 3600000) return
    run(["today"])
  }

  Process {
    id: proc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handle(proc.command[3], text)
    }
  }
  Process {
    id: waiter
    command: ["python3", "-I", root.helper, "pair-wait", "--lang", lang.code]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var r = {}
        try { r = JSON.parse(text) } catch (e) {}
        if (r.status === "approved") { root.mode = "loading"; root.load(true) }
        else { root.mode = "unpaired"; root.error = lang.t("Время на подтверждение вышло — попробуй ещё раз", "Time to confirm ran out — try again") }
      }
    }
  }

  function handle(cmd, text) {
    var r = {}
    try { r = JSON.parse(text) } catch (e) { error = "discodrive-photos.py: " + (text.trim() || lang.t("нет ответа", "no answer")); return }
    if (cmd === "pair-start") {
      if (r.error) { error = r.error; return }
      pairCode = r.code; pairUrl = r.url; error = ""; mode = "pairing"
      waiter.running = true
      return
    }
    error = r.error || ""
    if (r.paired === false) { mode = "unpaired"; items = []; return }
    web = r.web || ""
    loadedDate = r.date || ""
    loadedAt = Date.now()
    var keepId = items.length > 0 ? items[index].id : ""
    items = r.items || []
    var at = 0
    for (var i = 0; i < items.length; i++) if (items[i].id === keepId) at = i
    index = at
    mode = items.length > 0 ? "ready" : "empty"
    show(index, false)
  }

  Connections {
    target: center
    function onOpenedChanged() { if (center.opened) root.load(false) }
  }
  Component.onCompleted: load(true)

  // ---- slideshow: two layers, crossfade
  property bool frontA: true
  function show(i, animate) {
    if (items.length === 0) return
    index = (i + items.length) % items.length
    var src = "file://" + items[index].file
    var next = frontA ? imgB : imgA
    next.source = src
    if (!animate) { (frontA ? imgA : imgB).source = src; return }
    frontA = !frontA
  }
  Timer {
    interval: root.slideSeconds * 1000
    running: center.opened && root.mode === "ready" && root.items.length > 1 && !hover.hovered
    repeat: true
    onTriggered: root.show(root.index + 1, true)
  }

  function yearsAgo(item) {
    var n = new Date().getFullYear() - item.year
    var a = n % 10, b = n % 100
    if (!lang.ru) return n === 1 ? "1 year ago" : n + " years ago"
    var w = (a === 1 && b !== 11) ? "год" : (a >= 2 && a <= 4 && (b < 12 || b > 14)) ? "года" : "лет"
    return n + " " + w + " назад"
  }
  readonly property var cur: items.length > 0 ? items[index] : null

  Column {
    id: body
    width: root.width
    spacing: Style.space(6)

    // ---- frame
    Item {
      id: frame
      visible: root.mode === "ready"
      width: parent.width
      height: Math.round(width * root.aspect)

      Rectangle {
        anchors.fill: parent
        radius: Style.space(8)
        color: Qt.alpha(center.foreground, 0.06)
      }
      Item {
        id: clipBox
        anchors.fill: parent
        layer.enabled: true
        layer.effect: null
        clip: true
        Image {
          id: imgA
          anchors.fill: parent
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          sourceSize.width: Math.round(frame.width * 2)
          opacity: root.frontA ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
        }
        Image {
          id: imgB
          anchors.fill: parent
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          sourceSize.width: Math.round(frame.width * 2)
          opacity: root.frontA ? 0 : 1
          Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
        }
        // caption over a gradient
        Rectangle {
          anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
          height: caption.implicitHeight + Style.space(28)
          gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.7) }
          }
        }
        Column {
          id: caption
          anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
          anchors.margins: Style.space(10)
          spacing: Style.space(1)
          Text {
            textFormat: Text.PlainText
            text: root.cur ? root.yearsAgo(root.cur) + " · " + root.cur.year : ""
            color: "white"
            font.family: center.textFamily; font.pixelSize: Style.font.body; font.bold: true
          }
          Text {
            visible: text !== ""
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.cur ? root.cur.place : ""
            color: "white"; opacity: 0.8
            font.family: center.textFamily; font.pixelSize: Style.font.caption
          }
        }
        Text {
          visible: !!root.cur && root.cur.kind === "video"
          anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Style.space(8)
          textFormat: Text.PlainText
          text: ""
          color: "white"
          font.family: center.fontFamily; font.pixelSize: Style.font.title
        }
      }

      HoverHandler { id: hover }

      // click: left third goes back, right third forward, middle opens DiscoDrive
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: function(m) {
          if (m.x < width / 3) root.show(root.index - 1, true)
          else if (m.x > width * 2 / 3) root.show(root.index + 1, true)
          else if (root.web !== "") center.openUrl(root.web)
        }
      }
      Text {
        visible: hover.hovered && root.items.length > 1
        anchors.verticalCenter: parent.verticalCenter; x: Style.space(8)
        textFormat: Text.PlainText; text: ""; color: "white"
        style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.4)
        font.family: center.fontFamily; font.pixelSize: Style.font.title
      }
      Text {
        visible: hover.hovered && root.items.length > 1
        anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: Style.space(8)
        textFormat: Text.PlainText; text: ""; color: "white"
        style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.4)
        font.family: center.fontFamily; font.pixelSize: Style.font.title
      }
    }

    // ---- states without a photo
    Text {
      visible: root.mode === "loading"
      textFormat: Text.PlainText
      text: lang.t("Загружаю…", "Loading…")
      color: center.foreground; opacity: 0.6
      font.family: center.textFamily; font.pixelSize: Style.font.body
    }
    Text {
      visible: root.mode === "empty"
      textFormat: Text.PlainText
      text: lang.t("Сегодня воспоминаний нет", "No memories today")
      color: center.foreground; opacity: 0.6
      font.family: center.textFamily; font.pixelSize: Style.font.body
    }

    Column {
      visible: root.mode === "unpaired"
      width: parent.width
      spacing: Style.space(6)
      Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: lang.t("Виджет подключается к DiscoDrive как отдельное устройство. Отключить его можно в любой момент в списке устройств.", "The widget connects to DiscoDrive as a separate device. You can disconnect it at any time in the device list.")
        color: center.foreground; opacity: 0.7
        font.family: center.textFamily; font.pixelSize: Style.font.caption
      }
      Rectangle {
        width: connectLabel.implicitWidth + Style.space(24)
        height: connectLabel.implicitHeight + Style.space(10)
        radius: Style.space(6)
        color: connectMouse.containsMouse ? Qt.alpha(center.accent, 0.35) : Qt.alpha(center.accent, 0.2)
        Text {
          id: connectLabel
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: lang.t("Подключить", "Connect")
          color: center.foreground
          font.family: center.textFamily; font.pixelSize: Style.font.body; font.bold: true
        }
        MouseArea {
          id: connectMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.run(["pair-start"])
        }
      }
    }

    Column {
      visible: root.mode === "pairing"
      width: parent.width
      spacing: Style.space(4)
      Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: lang.t("Подтверди устройство «Omarchy · On this day» в DiscoDrive — на любом устройстве, где ты вошёл:", "Approve the device “Omarchy · On this day” in DiscoDrive — on any device where you are signed in:")
        color: center.foreground; opacity: 0.7
        font.family: center.textFamily; font.pixelSize: Style.font.caption
      }
      Text {
        textFormat: Text.PlainText
        text: root.pairCode
        color: center.accent
        font.family: center.fontFamily; font.pixelSize: Style.font.title * 1.6; font.bold: true
        font.letterSpacing: 2
      }
      Text {
        width: parent.width
        wrapMode: Text.WrapAnywhere
        textFormat: Text.PlainText
        text: root.pairUrl
        color: center.accent
        font.family: center.textFamily; font.pixelSize: Style.font.caption
        font.underline: urlMouse.containsMouse
        MouseArea {
          id: urlMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: center.openUrl(root.pairUrl)
        }
      }
      Text {
        textFormat: Text.PlainText
        text: lang.t("Жду подтверждения…", "Waiting for approval…")
        color: center.foreground; opacity: 0.5
        font.family: center.textFamily; font.pixelSize: Style.font.caption
      }
    }

    Text {
      visible: root.error !== ""
      width: parent.width
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: "⚠ " + root.error
      color: center.accent
      font.family: center.textFamily; font.pixelSize: Style.font.caption
    }
  }
}
