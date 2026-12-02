import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "."

// Month grid with week numbers and colored dots on days with events; the selected
// day's events below. Data comes from helpers/calendar-month.py, using the same
// feeds as the agenda (~/.config/omarchy/desktop-widgets/calendar.json).
Item {
  id: root

  KLang { id: lang }
  readonly property string langCode: lang.code
  onLangCodeChanged: refresh(0)

  // ---- settings
  readonly property int maxDots: 3
  readonly property int refreshMinutes: 5
  readonly property string helper: Quickshell.env("HOME") + "/.config/omarchy/plugins/kosmosoid.desktop-widgets/helpers/calendar-month.py"

  implicitHeight: body.implicitHeight

  // No title: the card has no header, the widget draws its own.
  property var agenda: null
  property double fetchedAt: 0
  property string fetchedFrom: ""
  property string fetchedLang: ""
  property bool pending: false
  property double now: Date.now()

  readonly property date today: { var d = new Date(now); d.setHours(0, 0, 0, 0); return d }
  property int viewYear: new Date().getFullYear()
  property int viewMonth: new Date().getMonth()
  property string selected: iso(new Date())

  readonly property var monthsNom: lang.monthsNom
  readonly property var weekdaysFull: lang.weekdays
  readonly property var weekHead: lang.weekHead

  function pad(n) { return n < 10 ? "0" + n : "" + n }
  function iso(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) }
  function fromIso(s) { var p = s.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]) }
  function addDays(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
  function isoWeek(d) {
    var t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
    var day = t.getUTCDay() || 7
    t.setUTCDate(t.getUTCDate() + 4 - day)
    var y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
    return Math.ceil(((t - y0) / 86400000 + 1) / 7)
  }

  // First Monday of the grid and 42 days (6 weeks).
  readonly property date gridStart: {
    var first = new Date(viewYear, viewMonth, 1)
    return addDays(first, -((first.getDay() + 6) % 7))
  }
  readonly property string gridFrom: iso(gridStart)

  function shiftMonth(n) {
    var d = new Date(viewYear, viewMonth + n, 1)
    viewYear = d.getFullYear(); viewMonth = d.getMonth()
  }
  function goToday() {
    var t = new Date()
    viewYear = t.getFullYear(); viewMonth = t.getMonth(); selected = iso(t)
  }
  function pick(dayIso) {
    selected = dayIso
    var d = fromIso(dayIso)
    if (d.getMonth() !== viewMonth || d.getFullYear() !== viewYear) { viewYear = d.getFullYear(); viewMonth = d.getMonth() }
  }
  onGridFromChanged: refresh(0)

  // ---- data
  function refresh(maxAge) {
    if (proc.running) { pending = true; return }
    if (fetchedFrom === gridFrom && fetchedLang === lang.code && Date.now() - fetchedAt < maxAge) return
    proc.command = ["python3", "-I", helper, "--from", gridFrom, "--days", "42", "--lang", lang.code]
    proc.running = true
  }
  Process {
    id: proc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var got = JSON.parse(text)
          if (got.from === root.gridFrom) {
            root.agenda = got
            root.fetchedFrom = got.from
            root.fetchedAt = Date.now()
            root.fetchedLang = root.langCode
          }
        } catch (e) {
          root.agenda = { events: [], errors: ["calendar-month.py: " + (text.trim() || lang.t("нет ответа", "no answer"))], calendars: [] }
        }
      }
    }
    onExited: if (root.pending) { root.pending = false; Qt.callLater(function() { root.refresh(0) }) }
  }
  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/desktop-widgets/calendar.json"
    watchChanges: true
    printErrors: false
    onFileChanged: root.refresh(0)
    onLoaded: root.refresh(0)
    onLoadFailed: root.refresh(0)
  }
  Connections {
    target: center
    function onOpenedChanged() { if (center.opened) { root.now = Date.now(); root.refresh(60000) } }
  }
  Timer {
    interval: 30000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: { root.now = Date.now(); root.refresh(root.refreshMinutes * 60000) }
  }

  // day -> { colors: [...], events: [...] }; multi-day events mark every day.
  readonly property var byDay: {
    var map = {}
    var evs = agenda && agenda.events ? agenda.events : []
    for (var i = 0; i < evs.length; i++) {
      var ev = evs[i]
      var s = new Date(ev.start), e = new Date(ev.end)
      var d = new Date(s.getFullYear(), s.getMonth(), s.getDate())
      var last = new Date(Math.max(s.getTime(), e.getTime() - 1))
      for (var guard = 0; d <= last && guard < 62; guard++) {
        var k = iso(d)
        if (!map[k]) map[k] = { colors: [], events: [] }
        if (map[k].colors.indexOf(ev.color) < 0) map[k].colors.push(ev.color)
        map[k].events.push(ev)
        d = addDays(d, 1)
      }
    }
    return map
  }
  readonly property var dayEvents: byDay[selected] ? byDay[selected].events : []

  function timeText(ev) {
    var s = new Date(ev.start), e = new Date(ev.end)
    function hm(d) { return Qt.formatTime(d, "HH:mm") }
    if (ev.allDay) {
      var last = new Date(e.getTime() - 1)
      return last.toDateString() === s.toDateString() ? lang.t("весь день", "all day")
        : lang.dayMonth(s) + " – " + lang.dayMonth(last)
    }
    if (s.toDateString() !== e.toDateString())
      return lang.dayMonth(s) + " " + hm(s) + " – " + lang.dayMonth(e) + " " + hm(e)
    return e > s ? hm(s) + " – " + hm(e) : hm(s)
  }
  function isLink(s) { return /^https?:\/\/\S+$/.test(s || "") }

  // ---- view
  readonly property real cellW: width / 8
  readonly property real cellH: Style.space(30)

  component NavButton: Text {
    id: nb
    signal clicked()
    textFormat: Text.PlainText
    color: center.foreground
    opacity: nbMouse.containsMouse ? 1 : 0.6
    font.family: center.fontFamily
    font.pixelSize: Style.font.title
    MouseArea {
      id: nbMouse
      anchors.fill: parent
      anchors.margins: -Style.space(4)
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: nb.clicked()
    }
  }

  Column {
    id: body
    width: root.width
    spacing: Style.space(6)

    // header: month and year, ‹ ● ›, "open calendar" button
    Item {
      width: parent.width
      height: monthLabel.implicitHeight
      Text {
        id: monthLabel
        textFormat: Text.PlainText
        text: root.monthsNom[root.viewMonth] + " " + root.viewYear
        color: center.foreground
        font.family: center.textFamily
        font.pixelSize: Style.font.title * 1.25
        font.bold: true
      }
      Row {
        anchors.right: parent.right
        anchors.verticalCenter: monthLabel.verticalCenter
        spacing: Style.space(12)
        NavButton { text: ""; onClicked: root.shiftMonth(-1) }
        NavButton { text: ""; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter; onClicked: root.goToday() }
        NavButton { text: ""; onClicked: root.shiftMonth(1) }
        NavButton {
          text: ""
          visible: !!(root.agenda && root.agenda.web)
          onClicked: center.openUrl(root.agenda.web)
        }
      }
    }

    // weekday names
    Row {
      Item { width: root.cellW; height: 1 }
      Repeater {
        model: root.weekHead
        Text {
          required property var modelData
          required property int index
          width: root.cellW
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: modelData
          color: center.foreground
          opacity: index >= 5 ? 0.45 : 0.6
          font.family: center.textFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    // grid
    Item {
      id: grid
      width: parent.width
      height: root.cellH * 6

      // weekend: a band across two columns
      Rectangle {
        x: root.cellW * 6 + Style.space(2)
        width: root.cellW * 2 - Style.space(4)
        height: parent.height
        radius: Style.space(8)
        color: Qt.alpha(center.foreground, 0.06)
      }

      Repeater {
        model: 6
        Text {
          required property int index
          x: 0
          y: index * root.cellH + Style.space(4)
          width: root.cellW
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.isoWeek(root.addDays(root.gridStart, index * 7))
          color: center.foreground
          opacity: 0.35
          font.family: center.textFamily
          font.pixelSize: Style.font.caption
        }
      }

      Repeater {
        model: 42
        Item {
          id: cell
          required property int index
          readonly property date day: root.addDays(root.gridStart, index)
          readonly property string key: root.iso(day)
          readonly property bool inMonth: day.getMonth() === root.viewMonth
          readonly property bool isToday: day.getTime() === root.today.getTime()
          readonly property bool isSelected: key === root.selected
          readonly property var marks: root.byDay[key] ? root.byDay[key].colors : []

          x: root.cellW * (1 + index % 7)
          y: root.cellH * Math.floor(index / 7)
          width: root.cellW
          height: root.cellH

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Style.space(1)
            width: Math.min(parent.width - Style.space(4), Style.space(26))
            height: num.implicitHeight + Style.space(3)
            radius: Style.space(6)
            color: cell.isSelected ? Qt.alpha(center.accent, 0.25) : cellMouse.containsMouse ? Qt.alpha(center.foreground, 0.08) : "transparent"
            border.width: cell.isToday ? 2 : 0
            border.color: center.accent
          }
          Text {
            id: num
            anchors.horizontalCenter: parent.horizontalCenter
            y: Style.space(2)
            textFormat: Text.PlainText
            text: cell.day.getDate()
            color: center.foreground
            opacity: cell.inMonth ? 1 : 0.35
            font.family: center.textFamily
            font.pixelSize: Style.font.body
            font.bold: cell.isToday || cell.isSelected
            font.features: { "tnum": 1 }
          }
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: num.bottom
            anchors.topMargin: Style.space(2)
            spacing: Style.space(2)
            opacity: cell.inMonth ? 1 : 0.5
            Repeater {
              model: cell.marks.slice(0, root.maxDots)
              Rectangle {
                required property var modelData
                width: Style.space(4); height: width; radius: width / 2
                color: modelData
              }
            }
          }
          MouseArea {
            id: cellMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.pick(cell.key)
          }
        }
      }

      // mouse wheel flips months
      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: function(ev) {
          acc += ev.angleDelta.y
          if (acc <= -120) { root.shiftMonth(1); acc = 0 }
          else if (acc >= 120) { root.shiftMonth(-1); acc = 0 }
        }
      }
    }

    Rectangle { width: parent.width; height: 1; color: center.foreground; opacity: 0.12 }

    // selected day
    Item {
      width: parent.width
      height: dayName.implicitHeight
      Text {
        id: dayName
        textFormat: Text.PlainText
        text: root.weekdaysFull[root.fromIso(root.selected).getDay()]
        color: center.foreground
        font.family: center.textFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }
      Text {
        anchors.right: parent.right
        anchors.baseline: dayName.baseline
        textFormat: Text.PlainText
        text: lang.dayMonth(root.fromIso(root.selected))
        color: center.foreground
        opacity: 0.6
        font.family: center.textFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }
    }

    Text {
      visible: !!root.agenda && !root.agenda.setup && root.dayEvents.length === 0
      textFormat: Text.PlainText
      text: lang.t("Нет событий", "No events")
      color: center.foreground
      opacity: 0.5
      font.family: center.textFamily
      font.pixelSize: Style.font.body
    }
    Text {
      visible: !!root.agenda && !!root.agenda.setup
      width: parent.width
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: lang.t("Нет ссылок на календари: добавь их в ", "No calendar links: add them to ") + (root.agenda && root.agenda.config ? root.agenda.config : "calendar.json")
      color: center.foreground
      opacity: 0.6
      font.family: center.textFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: root.dayEvents
      Item {
        id: ev
        required property var modelData
        width: body.width
        height: col.implicitHeight
        Rectangle {
          x: 0; y: Style.space(5)
          width: Style.space(7); height: width; radius: width / 2
          color: ev.modelData.color
        }
        Column {
          id: col
          x: Style.space(14)
          width: parent.width - x
          Text {
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: ev.modelData.title
            color: center.foreground
            font.family: center.textFamily
            font.pixelSize: Style.font.body
          }
          Text {
            id: loc
            visible: ev.modelData.location !== ""
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: ev.modelData.location
            color: root.isLink(ev.modelData.location) ? center.accent : center.foreground
            opacity: root.isLink(ev.modelData.location) ? (locMouse.containsMouse ? 1 : 0.85) : 0.55
            font.family: center.textFamily
            font.pixelSize: Style.font.caption
            font.underline: root.isLink(ev.modelData.location) && locMouse.containsMouse
            MouseArea {
              id: locMouse
              anchors.fill: parent
              enabled: root.isLink(ev.modelData.location)
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: center.openUrl(ev.modelData.location)
            }
          }
          Text {
            textFormat: Text.PlainText
            text: root.timeText(ev.modelData)
            color: center.foreground
            opacity: 0.55
            font.family: center.textFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    Repeater {
      model: root.agenda && root.agenda.errors ? root.agenda.errors : []
      Text {
        required property var modelData
        width: body.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: "⚠ " + modelData
        color: center.accent
        font.family: center.textFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
