import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "."

// Weather: now, the next hours and five days. Data from Open-Meteo, no API key.
// Location is the one Omarchy uses for its bar weather (~/.local/state/omarchy/settings/weather.json).
Item {
  id: root

  KLang { id: lang }

  // ---- settings
  readonly property var fallback: ({ name: "Amsterdam", latitude: 52.37, longitude: 4.9 })
  readonly property int refreshMinutes: 15
  readonly property int hourStep: 2      // hours between columns
  readonly property int hourCount: 6     // number of hourly columns
  readonly property int dayCount: 5

  readonly property string title: lang.t("Погода", "Weather")
  readonly property string detail: place.name + (error !== "" && report ? lang.t(" · нет связи", " · offline") : "")
  function titleClicked() { root.fetch(true) }

  implicitHeight: report ? content.implicitHeight : status.implicitHeight

  property var place: fallback
  property var report: null
  property string error: ""
  property double fetchedAt: 0

  FileView {
    id: locationFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var d = JSON.parse(text())
        var lat = parseFloat(d.latitude), lon = parseFloat(d.longitude)
        if (Math.abs(lat) <= 90 && Math.abs(lon) <= 180) {
          root.place = { name: String(d.name || "").trim() || "—", latitude: lat, longitude: lon }
          root.fetch(true)
          return
        }
      } catch (e) {}
      root.place = root.fallback
    }
    onLoadFailed: root.place = root.fallback
  }

  function url() {
    return "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + place.latitude + "&longitude=" + place.longitude
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day"
      + "&hourly=temperature_2m,weather_code,is_day,precipitation_probability"
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"
      + "&wind_speed_unit=ms&timezone=auto&forecast_days=" + Math.max(dayCount, 2)
  }

  function fetch(force) {
    if (req.running) return
    if (!force && Date.now() - fetchedAt < refreshMinutes * 60000) return
    req.command = ["curl", "-fsS", "--max-time", "10", url()]
    req.running = true
  }

  Process {
    id: req
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          if (!data.current) throw new Error(lang.t("пустой ответ", "empty response"))
          root.report = data
          root.error = ""
          root.fetchedAt = Date.now()
        } catch (e) {
          root.error = String(e.message || e)
        }
      }
    }
    onExited: function(code) { if (code !== 0) root.error = "curl " + code }
  }

  // Only while visible: nobody looking, nothing fetched.
  Timer {
    interval: 60000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.fetch(false)
  }

  // ---- WMO codes -> Nerd Font glyph and label
  function glyph(code, day) {
    if (code === 0) return day ? "" : ""                 // clear
    if (code <= 2) return day ? "" : ""                  // partly cloudy
    if (code === 3) return ""                                   // overcast
    if (code === 45 || code === 48) return ""                  // fog
    if (code >= 51 && code <= 57) return ""                    // drizzle
    if ((code >= 61 && code <= 65) || (code >= 80 && code <= 82)) return "" // rain
    if (code === 66 || code === 67) return ""                  // freezing rain
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "" // snow
    if (code >= 95) return ""                                   // thunderstorm
    return ""
  }
  function describe(code) {
    if (!lang.ru) {
      var en = { 0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast",
        45: "Fog", 48: "Rime fog", 51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle",
        56: "Freezing drizzle", 57: "Freezing drizzle", 61: "Light rain", 63: "Rain", 65: "Heavy rain",
        66: "Freezing rain", 67: "Freezing rain", 71: "Light snow", 73: "Snow", 75: "Heavy snow",
        77: "Snow grains", 80: "Showers", 81: "Showers", 82: "Heavy showers", 85: "Snow showers", 86: "Heavy snow showers",
        95: "Thunderstorm", 96: "Thunderstorm with hail", 99: "Thunderstorm with hail" }
      return en[code] !== undefined ? en[code] : "—"
    }
    var names = { 0: "Ясно", 1: "Почти ясно", 2: "Переменная облачность", 3: "Пасмурно",
      45: "Туман", 48: "Изморозь", 51: "Лёгкая морось", 53: "Морось", 55: "Сильная морось",
      56: "Ледяная морось", 57: "Ледяная морось", 61: "Небольшой дождь", 63: "Дождь", 65: "Ливень",
      66: "Ледяной дождь", 67: "Ледяной дождь", 71: "Небольшой снег", 73: "Снег", 75: "Сильный снег",
      77: "Снежная крупа", 80: "Ливни", 81: "Ливни", 82: "Сильные ливни", 85: "Снегопад", 86: "Сильный снегопад",
      95: "Гроза", 96: "Гроза с градом", 99: "Гроза с градом" }
    return names[code] !== undefined ? names[code] : "—"
  }
  function deg(t) {
    var n = Math.round(t)
    return (n < 0 ? "−" + Math.abs(n) : String(n)) + "°"
  }
  function dayName(iso, i) {
    if (i === 0) return lang.t("Сегодня", "Today")
    if (i === 1) return lang.t("Завтра", "Tomorrow")
    var p = iso.split("-")
    return lang.weekdaysShort[new Date(+p[0], +p[1] - 1, +p[2]).getDay()]
  }

  readonly property var cur: report ? report.current : null
  readonly property var hours: {
    if (!report) return []
    var h = report.hourly, now = report.current.time.slice(0, 13), start = 0
    for (var i = 0; i < h.time.length; i++) if (h.time[i].slice(0, 13) >= now) { start = i; break }
    var out = []
    for (var k = 0; k < hourCount; k++) {
      var j = start + k * hourStep
      if (j >= h.time.length) break
      out.push({ label: k === 0 ? lang.t("Сейчас", "Now") : h.time[j].slice(11, 16), t: h.temperature_2m[j],
                 code: h.weather_code[j], day: h.is_day[j] === 1, rain: h.precipitation_probability[j] })
    }
    return out
  }
  readonly property var days: {
    if (!report) return []
    var d = report.daily, out = []
    for (var i = 0; i < Math.min(dayCount, d.time.length); i++)
      out.push({ label: dayName(d.time[i], i), min: d.temperature_2m_min[i], max: d.temperature_2m_max[i],
                 code: d.weather_code[i], rain: d.precipitation_probability_max[i] })
    return out
  }
  readonly property real weekMin: days.length ? Math.min.apply(null, days.map(function(d) { return d.min })) : 0
  readonly property real weekMax: days.length ? Math.max.apply(null, days.map(function(d) { return d.max })) : 1

  Text {
    id: status
    visible: !root.report
    textFormat: Text.PlainText
    text: root.error !== "" ? lang.t("Не удалось загрузить: ", "Could not load: ") + root.error + lang.t("\nНажми на заголовок, чтобы повторить.", "\nClick the title to retry.") : lang.t("Загружаю…", "Loading…")
    color: center.foreground
    opacity: 0.6
    font.family: center.textFamily
    font.pixelSize: Style.font.body
  }

  Column {
    id: content
    visible: !!root.report
    width: parent.width
    spacing: Style.space(10)

    // ---- now
    Row {
      spacing: Style.space(10)
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.cur ? root.glyph(root.cur.weather_code, root.cur.is_day === 1) : ""
        color: center.accent
        font.family: center.fontFamily
        font.pixelSize: Style.font.title * 2.6
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.cur ? root.deg(root.cur.temperature_2m) : ""
        color: center.foreground
        font.family: center.textFamily
        font.pixelSize: Style.font.title * 2.2
        font.weight: Font.Light
      }
      Column {
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)
        Text {
          textFormat: Text.PlainText
          text: root.cur ? root.describe(root.cur.weather_code) : ""
          color: center.foreground
          font.family: center.textFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
        Text {
          textFormat: Text.PlainText
          text: root.cur ? lang.t("Ощущается ", "Feels like ") + root.deg(root.cur.apparent_temperature) : ""
          color: center.foreground
          opacity: 0.6
          font.family: center.textFamily
          font.pixelSize: Style.font.caption
        }
        Text {
          textFormat: Text.PlainText
          text: root.cur ? lang.t("Ветер ", "Wind ") + Math.round(root.cur.wind_speed_10m) + lang.t(" м/с · влажность ", " m/s · humidity ") + root.cur.relative_humidity_2m + "%" : ""
          color: center.foreground
          opacity: 0.6
          font.family: center.textFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    // ---- hourly
    Row {
      width: parent.width
      Repeater {
        model: root.hours
        Column {
          required property var modelData
          width: content.width / Math.max(1, root.hours.length)
          spacing: Style.space(2)
          Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: modelData.label
            color: center.foreground; opacity: 0.6
            font.family: center.textFamily; font.pixelSize: Style.font.caption
          }
          Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.glyph(modelData.code, modelData.day)
            color: center.foreground
            font.family: center.fontFamily; font.pixelSize: Style.font.title * 1.2
          }
          Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.deg(modelData.t)
            color: center.foreground
            font.family: center.textFamily; font.pixelSize: Style.font.body
          }
          Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: modelData.rain >= 20 ? modelData.rain + "%" : " "
            color: center.accent
            font.family: center.textFamily; font.pixelSize: Style.font.caption
          }
        }
      }
    }

    Rectangle { width: parent.width; height: 1; color: center.foreground; opacity: 0.12 }

    // ---- daily: bar spans the week's min to max
    Column {
      width: parent.width
      spacing: Style.space(4)
      Repeater {
        model: root.days
        Item {
          id: dayRow
          required property var modelData
          width: content.width
          height: Math.max(dayLabel.implicitHeight, dayIcon.implicitHeight)

          readonly property real span: Math.max(1, root.weekMax - root.weekMin)

          Text {
            id: dayLabel
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.24
            textFormat: Text.PlainText
            text: dayRow.modelData.label
            color: center.foreground
            font.family: center.textFamily; font.pixelSize: Style.font.body
          }
          Text {
            id: dayIcon
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width * 0.24
            width: parent.width * 0.1
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.glyph(dayRow.modelData.code, true)
            color: center.foreground
            font.family: center.fontFamily; font.pixelSize: Style.font.title
          }
          Text {
            id: lo
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width * 0.36
            width: parent.width * 0.12
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: root.deg(dayRow.modelData.min)
            color: center.foreground; opacity: 0.6
            font.family: center.textFamily; font.pixelSize: Style.font.body
          }
          Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width * 0.51
            width: parent.width * 0.34
            height: Style.space(4)
            radius: height / 2
            color: Qt.alpha(center.foreground, 0.12)
            Rectangle {
              x: track.width * (dayRow.modelData.min - root.weekMin) / dayRow.span
              width: Math.max(height, track.width * (dayRow.modelData.max - dayRow.modelData.min) / dayRow.span)
              height: parent.height
              radius: parent.radius
              color: center.accent
            }
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            width: parent.width * 0.13
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: root.deg(dayRow.modelData.max)
            color: center.foreground
            font.family: center.textFamily; font.pixelSize: Style.font.body
          }
        }
      }
    }
  }
}
