import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "."

// Upcoming events from ICS calendar feeds (DiscoDrive subscription links or any ICS URL).
// Data comes from helpers/calendar-agenda.py; feeds are listed in
// ~/.config/omarchy/desktop-widgets/calendar.json.
Item {
  id: root

  KLang { id: lang }
  readonly property string langCode: lang.code
  onLangCodeChanged: refresh(0)

  // ---- settings
  readonly property int refreshMinutes: 5
  readonly property int maxItems: 12
  readonly property string helper: Quickshell.env("HOME") + "/.config/omarchy/plugins/kosmosoid.desktop-widgets/helpers/calendar-agenda.py"

  readonly property string title: lang.t("Календарь", "Calendar")
  readonly property string detail: {
    if (!agenda) return "DiscoDrive"
    if (agenda.setup) return lang.t("не настроен", "not set up")
    var n = (agenda.events || []).length
    return n === 0 ? "DiscoDrive" : lang.count(n, "событие", "события", "событий", "event", "events") + " · " + (agenda.days || 7) + lang.t(" дн.", " days")
  }
  function titleClicked() {
    if (agenda && agenda.web) center.openUrl(agenda.web)
    else root.refresh(0)
  }

  implicitHeight: body.implicitHeight

  property var agenda: null
  property double fetchedAt: 0
  property double now: Date.now()

  function plural(n, one, few, many) {
    var a = n % 10, b = n % 100
    if (a === 1 && b !== 11) return one
    if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return few
    return many
  }

  // maxAge: how old the data may be (ms); 0 refreshes now.
  function refresh(maxAge) {
    if (proc.running) { pending = true; return }
    if (Date.now() - fetchedAt < maxAge) return
    proc.running = true
  }
  property bool pending: false

  // Settings edited (feed added, color changed): reload right away.
  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/desktop-widgets/calendar.json"
    watchChanges: true
    printErrors: false
    onFileChanged: root.refresh(0)
    onLoaded: root.refresh(0)
    onLoadFailed: root.refresh(0)
  }

  // Became visible: data no older than a minute.
  Connections {
    target: center
    function onOpenedChanged() { if (center.opened) root.refresh(60000) }
  }

  Process {
    id: proc
    onExited: if (root.pending) { root.pending = false; Qt.callLater(function() { root.refresh(0) }) }
    command: ["python3", "-I", root.helper, "--lang", lang.code]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          root.agenda = JSON.parse(text)
          root.fetchedAt = Date.now()
        } catch (e) {
          root.agenda = { events: [], errors: ["calendar-agenda.py: " + (text.trim() || lang.t("нет ответа", "no answer"))] }
        }
      }
    }
  }

  Timer {
    interval: 30000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: { root.now = Date.now(); root.refresh(root.refreshMinutes * 60000) }
  }

  // ---- labels

  function dateOf(iso) { var p = iso.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]) }
  function dayTitle(iso) {
    var d = dateOf(iso), t = new Date(now); t.setHours(0, 0, 0, 0)
    var diff = Math.round((d - t) / 86400000)
    var date = lang.dayMonth(d)
    if (diff === 0) return lang.t("Сегодня, ", "Today, ") + date
    if (diff === 1) return lang.t("Завтра, ", "Tomorrow, ") + date
    return lang.weekdays[d.getDay()] + ", " + date
  }
  function hm(d) { return Qt.formatTime(d, "HH:mm") }
  function timeText(ev) {
    var s = new Date(ev.start), e = new Date(ev.end)
    if (ev.allDay) {
      var last = new Date(e.getTime() - 1)
      if (last.toDateString() === s.toDateString()) return lang.t("весь день", "all day")
      return lang.t("до ", "until ") + lang.dayMonth(last)
    }
    if (s.toDateString() !== e.toDateString()) return hm(s) + " → " + lang.dayMonthShort(e)
    return e.getTime() > s.getTime() ? hm(s) + "–" + hm(e) : hm(s)
  }

  // Flat list: day headers and events, at most maxItems events.
  readonly property var rows: {
    var out = [], evs = agenda && agenda.events ? agenda.events : [], lastDay = ""
    for (var i = 0; i < Math.min(evs.length, maxItems); i++) {
      var ev = evs[i]
      if (ev.day !== lastDay) { out.push({ header: true, text: dayTitle(ev.day) }); lastDay = ev.day }
      var s = new Date(ev.start).getTime(), e = new Date(ev.end).getTime()
      out.push({ header: false, ev: ev, past: e <= now && !ev.allDay, live: s <= now && now < e && !ev.allDay })
    }
    return out
  }
  readonly property int hidden: agenda && agenda.events ? Math.max(0, agenda.events.length - maxItems) : 0

  Column {
    id: body
    width: root.width
    spacing: Style.space(3)

    Text {
      visible: !root.agenda
      textFormat: Text.PlainText
      text: lang.t("Загружаю…", "Loading…")
      color: center.foreground; opacity: 0.6
      font.family: center.textFamily; font.pixelSize: Style.font.body
    }

    Text {
      visible: !!root.agenda && !!root.agenda.setup
      width: parent.width
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: lang.t("В DiscoDrive открой Календарь → «Ссылка-подписка (только чтение)», создай ссылку, скопируй https-адрес и положи его в\n", "In DiscoDrive open Calendar → “Subscription link (read-only)”, create a link, copy the https address and put it into\n")
        + (root.agenda && root.agenda.config ? root.agenda.config : "calendar.json") + ":\n"
        + "{\"feeds\": [{\"url\": \"https://…/cal/….ics\"}]}"
      color: center.foreground; opacity: 0.7
      font.family: center.textFamily; font.pixelSize: Style.font.caption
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
        font.family: center.textFamily; font.pixelSize: Style.font.caption
      }
    }

    Text {
      visible: !!root.agenda && !root.agenda.setup && root.rows.length === 0 && (root.agenda.errors || []).length === 0
      textFormat: Text.PlainText
      text: lang.t("Ничего на ближайшие ", "Nothing in the next ") + (root.agenda && root.agenda.days ? root.agenda.days : 7) + lang.t(" дн.", " days")
      color: center.foreground; opacity: 0.6
      font.family: center.textFamily; font.pixelSize: Style.font.body
    }

    Repeater {
      model: root.rows
      Item {
        id: row
        required property var modelData
        required property int index
        width: body.width
        height: modelData.header ? head.implicitHeight + (index > 0 ? Style.space(6) : 0) : Math.max(line1.implicitHeight + (line2.visible ? line2.implicitHeight : 0), Style.space(14)) + Style.space(2)
        opacity: modelData.past ? 0.45 : 1

        Text {
          id: head
          visible: row.modelData.header
          anchors.bottom: parent.bottom
          textFormat: Text.PlainText
          text: row.modelData.header ? row.modelData.text : ""
          color: center.foreground; opacity: 0.6
          font.family: center.textFamily; font.pixelSize: Style.font.caption; font.bold: true
        }

        Rectangle {
          visible: !row.modelData.header
          x: 0; y: Style.space(1)
          width: Style.space(3); height: parent.height - Style.space(2)
          radius: width / 2
          color: row.modelData.ev ? row.modelData.ev.color : "transparent"
        }

        Text {
          id: time
          visible: !row.modelData.header
          x: Style.space(9)
          width: parent.width * 0.27
          textFormat: Text.PlainText
          text: row.modelData.ev ? root.timeText(row.modelData.ev) : ""
          color: row.modelData.live ? center.accent : center.foreground
          opacity: row.modelData.live ? 1 : 0.7
          font.family: center.textFamily; font.pixelSize: Style.font.body
          font.features: { "tnum": 1 }
        }

        Text {
          id: line1
          visible: !row.modelData.header
          x: time.x + time.width + Style.space(4)
          width: parent.width - x
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: row.modelData.ev ? (row.modelData.live ? "● " : "") + row.modelData.ev.title : ""
          color: row.modelData.live ? center.accent : center.foreground
          font.family: center.textFamily; font.pixelSize: Style.font.body
          font.bold: !!row.modelData.live
        }
        Text {
          id: line2
          visible: !row.modelData.header && !!row.modelData.ev && row.modelData.ev.location !== ""
          anchors.top: line1.bottom
          x: line1.x
          width: line1.width
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: row.modelData.ev ? row.modelData.ev.location : ""
          color: center.foreground; opacity: 0.55
          font.family: center.textFamily; font.pixelSize: Style.font.caption
        }
      }
    }

    Text {
      visible: root.hidden > 0
      topPadding: Style.space(4)
      textFormat: Text.PlainText
      text: lang.t("и ещё ", "and ") + lang.count(root.hidden, "событие", "события", "событий", "more event", "more events")
      color: center.foreground; opacity: 0.5
      font.family: center.textFamily; font.pixelSize: Style.font.caption
    }
  }
}
