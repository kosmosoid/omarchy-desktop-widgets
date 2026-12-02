import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

// One desktop card. A widget is the same kind of file as a notification-center widget and
// sees a "center" object with the same fields. opened = no windows on this monitor's
// workspace, i.e. the card is visible, so widgets don't hit the network while covered.
PanelWindow {
  id: win

  required property var modelData          // "index@screen"
  property string configPath: ""

  readonly property int idx: parseInt(String(modelData).split("@")[0])
  readonly property string screenName: String(modelData).slice(String(modelData).indexOf("@") + 1)
  readonly property string home: Quickshell.env("HOME")

  // ---- this card's entry in desktop-widgets.json
  property var entry: ({})
  FileView {
    id: cfg
    path: win.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var all = JSON.parse(text()).widgets || []
        if (all[win.idx]) win.entry = all[win.idx]
      } catch (e) { }
    }
  }
  readonly property string file: {
    var f = String(entry.file || "")
    if (f === "") return ""
    f = f.replace(/^~(?=\/)/, home)
    return f.charAt(0) === "/" ? f : String(Qt.resolvedUrl("widgets/" + f)).replace(/^[a-z]+:\/\//, "")
  }
  readonly property string anchorName: String(entry.anchor || "top-right")
  readonly property real posX: Number(entry.x || 0)
  readonly property real posY: Number(entry.y || 0)

  screen: {
    var s = Quickshell.screens
    for (var i = 0; i < s.length; i++) if (s[i].name === screenName) return s[i]
    return s[0]
  }
  color: "transparent"
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0
  WlrLayershell.namespace: "omarchy-desktop-widgets"
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  anchors.top: anchorName.indexOf("top") === 0
  anchors.bottom: anchorName.indexOf("bottom") === 0
  anchors.left: anchorName.indexOf("left") > 0
  anchors.right: anchorName.indexOf("right") > 0
  margins.top: anchors.top ? posY : 0
  margins.bottom: anchors.bottom ? posY : 0
  margins.left: anchors.left ? posX : 0
  margins.right: anchors.right ? posX : 0

  implicitWidth: Number(entry.width || 420)
  implicitHeight: Math.max(1, card.implicitHeight)

  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property bool uncovered: !workspace || workspace.toplevels.values.length === 0

  // ---- language of the card's own messages (widgets translate themselves with KLang)
  property string langSetting: "en"
  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || win.home + "/.config") + "/omarchy/desktop-widgets/settings.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { win.langSetting = String(JSON.parse(text()).language || "en") } catch (e) { win.langSetting = "en" } }
  }
  readonly property bool ru: langSetting === "ru" || (langSetting !== "en" && String(Commons.I18n.language).indexOf("ru") === 0)
  function t(r, e) { return ru ? r : e }

  // What the widget sees, as in the notification center.
  property QtObject center: QtObject {
    readonly property color foreground: Commons.Color.foreground
    readonly property color accent: Commons.Color.accent
    readonly property string fontFamily: Style.font.family
    readonly property string textFamily: "Liberation Sans"
    readonly property bool opened: win.uncovered
    property bool carrying: false
    function close() { }
    function openUrl(url) { if (/^https?:\/\//i.test(String(url))) Qt.openUrlExternally(url) }
  }

  property Item widget: null
  property string error: ""
  readonly property string fileName: file.split("/").pop()
  readonly property string title: error !== "" ? fileName : entry.title !== undefined ? String(entry.title) : widget && widget.title !== undefined ? String(widget.title) : ""
  readonly property string detail: error !== "" ? t("не загрузился", "failed to load") : widget && widget.detail !== undefined ? String(widget.detail) : ""
  readonly property bool opens: widget !== null && error === "" && typeof widget.titleClicked === "function"

  function load() {
    if (file === "") return
    var old = widget
    widget = null
    error = ""
    if (old) old.destroy()
    if (source.text() === "") { error = t("файл не найден: ", "file not found: ") + file; return }
    try {
      var made = Qt.createQmlObject(source.text(), slot, Util.fileUrl(file))
      if (made instanceof Item) widget = made
      else error = t("виджет должен быть Item", "a widget has to be an Item")
    } catch (failure) {
      var all = failure.qmlErrors || []
      error = all.length === 0 ? String(failure) : all.map(function(one) { return t("строка ", "line ") + one.lineNumber + ": " + one.message }).join("\n")
    }
    if (error !== "") console.warn("desktop-widgets", file, error)
  }

  FileView {
    id: source
    path: win.file
    watchChanges: true
    blockAllReads: true
    printErrors: false
    onFileChanged: settle.restart()
    onLoaded: win.load()
    onLoadFailed: win.load()
  }
  Timer { id: settle; interval: 150; onTriggered: { source.reload(); win.load() } }

  Binding { target: win.widget; property: "width"; value: slot.width; when: win.widget !== null }

  // ---- dragging: the window stays put while an outline follows the pointer; on release
  // the card moves there and anchors to the nearest corner.
  property bool dragging: false
  property real dragDX: 0
  property real dragDY: 0

  function finishDrag() {
    var g = ghost.item
    if (g && (Math.abs(dragDX) > 2 || Math.abs(dragDY) > 2)) {
      var left = g.gx, top = g.gy
      var right = g.width - left - win.width, bottom = g.height - top - win.height
      var h = left <= right ? "left" : "right", v = top <= bottom ? "top" : "bottom"
      save(v + "-" + h, Math.round(h === "left" ? left : right), Math.round(v === "top" ? top : bottom))
    }
    dragging = false
    dragDX = 0
    dragDY = 0
  }
  function save(anchor, x, y) {
    var j
    try { j = JSON.parse(cfg.text()) } catch (e) { return }
    if (!j || !Array.isArray(j.widgets) || !j.widgets[idx]) return
    j.widgets[idx].anchor = anchor
    j.widgets[idx].x = x
    j.widgets[idx].y = y
    var copy = {}
    for (var k in j.widgets[idx]) copy[k] = j.widgets[idx][k]
    entry = copy                         // right away, without waiting for the file to reload
    cfg.setText(JSON.stringify(j, null, 2) + "\n")
  }

  LazyLoader {
    id: ghost
    active: win.dragging
    PanelWindow {
      id: area
      screen: win.screen
      color: "transparent"
      anchors.top: true
      anchors.bottom: true
      anchors.left: true
      anchors.right: true
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0
      WlrLayershell.namespace: "omarchy-desktop-widgets-drag"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region { }

      readonly property real originX: win.anchors.left ? win.margins.left : width - win.margins.right - win.width
      readonly property real originY: win.anchors.top ? win.margins.top : height - win.margins.bottom - win.height
      readonly property real gx: Math.max(0, Math.min(width - win.width, originX + win.dragDX))
      readonly property real gy: Math.max(0, Math.min(height - win.height, originY + win.dragDY))

      Rectangle {
        x: area.gx
        y: area.gy
        width: win.width
        height: win.height
        radius: Style.cornerRadius
        color: Qt.alpha(Commons.Color.accent, 0.12)
        border.width: 2
        border.color: Commons.Color.accent
      }
    }
  }

  Rectangle {
    id: card
    anchors.fill: parent
    implicitHeight: inside.height + Style.space(22)
    readonly property color base: Commons.Color.popups.background
    readonly property real lift: 0.085
    color: Qt.rgba(base.r + (Commons.Color.foreground.r - base.r) * lift,
                   base.g + (Commons.Color.foreground.g - base.g) * lift,
                   base.b + (Commons.Color.foreground.b - base.b) * lift, 0.92)
    radius: Style.cornerRadius
    border.width: 1
    border.color: Qt.alpha(Commons.Color.foreground, 0.08)
    clip: true
    opacity: win.dragging ? 0.5 : 1

    DragHandler {
      id: drag
      target: null
      acceptedButtons: Qt.LeftButton
      dragThreshold: 8
      cursorShape: active ? Qt.ClosedHandCursor : Qt.ArrowCursor
      onActiveChanged: if (active) win.dragging = true; else win.finishDrag()
      onTranslationChanged: if (active) { win.dragDX = translation.x; win.dragDY = translation.y }
    }

    Column {
      id: inside
      x: Style.space(14)
      y: Style.space(11)
      width: parent.width - x * 2
      spacing: Style.space(8)

      Item {
        width: parent.width
        height: label.implicitHeight
        visible: win.title !== ""
        Text {
          id: label
          textFormat: Text.PlainText
          text: win.title
          width: parent.width - more.implicitWidth - Style.space(10)
          elide: Text.ElideRight
          font.family: win.center.textFamily
          font.pixelSize: Style.font.body
          font.bold: true
          font.underline: win.opens && titleMouse.containsMouse
          color: win.center.foreground
        }
        Text {
          id: more
          textFormat: Text.PlainText
          anchors.right: parent.right
          anchors.baseline: label.baseline
          text: win.detail
          font.family: win.center.textFamily
          font.pixelSize: Style.font.caption
          color: win.center.foreground
          opacity: 0.5
        }
        MouseArea {
          id: titleMouse
          anchors.fill: parent
          enabled: win.opens
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: win.widget.titleClicked()
        }
      }

      Item {
        id: slot
        width: parent.width
        height: win.widget ? win.widget.implicitHeight : 0
        visible: win.error === ""
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: win.error !== ""
        text: win.error
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        font.family: win.center.fontFamily
        font.pixelSize: Style.font.caption
        color: Commons.Color.urgent
      }
    }
  }
}
