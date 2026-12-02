import QtQuick
import Quickshell
import Quickshell.Io

// Desktop widgets: one window per widget on the Bottom layer (above the wallpaper, below windows).
// Layout: ~/.config/omarchy/desktop-widgets.json
//   {"widgets": [{"file": "month-calendar.qml", "anchor": "top-right", "x": 40, "y": 40, "width": 440, "monitor": ""}]}
// file: a name from this plugin's widgets/ folder, or a path (~/... works), e.g. a notification-center widget.
// anchor: top-left | top-right | bottom-left | bottom-right; x/y are offsets from those edges
// (the top one from below the bar); monitor: a name from hyprctl monitors, "*" for all, empty for the first.
// Cards can be dragged with the mouse: the nearest corner and offsets are saved back to this file.
Item {
  id: root
  width: 0
  height: 0
  visible: false

  property var shell: null
  property var manifest: null
  property var pluginRegistry: null
  property var barWidgetRegistry: null
  property string omarchyPath: ""

  readonly property string configPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/desktop-widgets.json"

  property var layout: []

  // First run: write a starter layout, so there is something to see and drag.
  readonly property string starter: JSON.stringify({ widgets: [
    { file: "weather.qml", anchor: "top-left", x: 40, y: 40, width: 420 },
    { file: "month-calendar.qml", anchor: "top-right", x: 40, y: 40, width: 440 }
  ] }, null, 2) + "\n"

  FileView {
    id: layoutFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var parsed = JSON.parse(text())
        root.layout = Array.isArray(parsed.widgets) ? parsed.widgets : []
      } catch (e) {
        console.warn("desktop-widgets: " + root.configPath + ": " + e)
      }
    }
    onLoadFailed: function(error) {
      root.layout = []
      if (error === FileViewError.FileNotFound) layoutFile.setText(root.starter)
    }
  }

  // Keys are "index@screen" strings, not objects: moving a card does not recreate its window,
  // each card reads its own entry from the file.
  readonly property var keys: {
    var out = [], screens = Quickshell.screens
    for (var i = 0; i < layout.length; i++) {
      var w = layout[i]
      if (!w || !w.file) continue
      var mon = String(w.monitor || "")
      for (var s = 0; s < screens.length; s++) {
        if (mon === "" ? s !== 0 : mon !== "*" && mon !== screens[s].name) continue
        out.push(i + "@" + screens[s].name)
      }
    }
    return out
  }

  Variants {
    model: root.keys
    DesktopCard { configPath: root.configPath }
  }
}
