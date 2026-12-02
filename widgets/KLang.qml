import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Widget language: ~/.config/omarchy/desktop-widgets/settings.json {"language": "en"|"ru"|"auto"}.
// Default is English; auto follows Omarchy (Setup -> Language). Use it in a widget as KLang { id: lang }.
// The capitalized file name tells the notification center it is a part, not a widget.
QtObject {
  id: lang

  property string setting: "en"
  readonly property string code: setting === "ru" || setting === "en" ? setting
    : (String(Commons.I18n.language).indexOf("ru") === 0 ? "ru" : "en")
  readonly property bool ru: code === "ru"

  property FileView settings: FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/desktop-widgets/settings.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { lang.setting = String(JSON.parse(text()).language || "en") } catch (e) { lang.setting = "en" }
    }
    onLoadFailed: lang.setting = "en"
  }

  function t(ruText, enText) { return ru ? ruText : enText }

  readonly property var monthsNom: ru
    ? ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"]
    : ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
  readonly property var monthsGen: ru
    ? ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
    : monthsNom
  // Sunday is 0, as in Date.getDay()
  readonly property var weekdays: ru
    ? ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"]
    : ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
  readonly property var weekdaysShort: ru
    ? ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
    : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  // Monday first, for the grid
  readonly property var weekHead: [1, 2, 3, 4, 5, 6, 0].map(function(i) { return weekdaysShort[i] })

  // "3 декабря" / "December 3"
  function dayMonth(d) { return ru ? d.getDate() + " " + monthsGen[d.getMonth()] : monthsNom[d.getMonth()] + " " + d.getDate() }
  function dayMonthShort(d) { return ru ? d.getDate() + " " + monthsGen[d.getMonth()].slice(0, 3) : monthsNom[d.getMonth()].slice(0, 3) + " " + d.getDate() }

  // plural(5, "событие", "события", "событий", "event", "events")
  function plural(n, one, few, many, enOne, enMany) {
    if (!ru) return n === 1 ? enOne : enMany
    var a = n % 10, b = n % 100
    if (a === 1 && b !== 11) return one
    if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return few
    return many
  }
  function count(n, one, few, many, enOne, enMany) { return n + " " + plural(n, one, few, many, enOne, enMany) }
}