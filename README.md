# Desktop widgets for Omarchy

macOS-style widgets for [Omarchy](https://omarchy.org): they sit on the wallpaper, under your windows, and show up when the workspace is empty. Drag a card anywhere; it remembers where you put it.

![Desktop widgets](docs/screenshot.png)

Each widget is one QML file, the same format as the widgets of [@jankeesvw's notification center](https://github.com/jankeesvw/omarchy-notification-center). So the same file can live on the desktop, in the notification center, or both.

## Install

Requires Omarchy 4.6 or newer (the Quickshell-based shell).

```sh
omarchy plugin add https://github.com/kosmosoid/omarchy-desktop-widgets --enable
```

On first start it creates `~/.config/omarchy/desktop-widgets.json` with the weather and the month calendar.

## Widgets in this repo

| File | What it shows | Needs |
|---|---|---|
| `weather.qml` | Now, the next hours, five days ([Open-Meteo](https://open-meteo.com), no key) | Location from Omarchy's weather setting |
| `month-calendar.qml` | Month grid with week numbers, dots on days with events, the selected day's events | ICS feeds in `calendar.json` |
| `agenda.qml` | Upcoming events as a list | ICS feeds in `calendar.json` |
| `on-this-day.qml` | Slideshow of this day's photos from past years | A [DiscoDrive](https://discodrive.app) server |

Any notification-center widget works too, for example the world clocks and stocks from @jankeesvw's repo: point `file` at its path.

## Layout

`~/.config/omarchy/desktop-widgets.json` — edits apply live:

```json
{
  "widgets": [
    { "file": "weather.qml",        "anchor": "top-left",     "x": 40, "y": 40, "width": 420 },
    { "file": "month-calendar.qml", "anchor": "top-right",    "x": 40, "y": 40, "width": 440 },
    { "file": "on-this-day.qml",    "anchor": "bottom-left",  "x": 40, "y": 40, "width": 420 },
    { "file": "~/.config/omarchy/notification-center/widgets/1-clocks.qml", "anchor": "bottom-right", "x": 40, "y": 40, "width": 440 }
  ]
}
```

- `file` — a name from this plugin's `widgets/` folder, or a path.
- `anchor` — `top-left`, `top-right`, `bottom-left` or `bottom-right`; `x`/`y` are offsets from those edges. Dragging rewrites them, snapping to the nearest corner.
- `monitor` — optional: a name from `hyprctl monitors`, `"*"` for every monitor; empty means the first one.
- `title` — optional: overrides the card title.

## Calendar

Works with any ICS link: [DiscoDrive](https://github.com/discodrive-cloud/discodrive) (Calendar → Subscription link), Google Calendar's secret address, iCloud public calendars, Fastmail, Nextcloud…

`~/.config/omarchy/desktop-widgets/calendar.json`:

```json
{
  "days": 7,
  "feeds": [
    { "url": "https://example.com/cal/<token>.ics", "name": "Work", "color": "#7aa2f7" },
    { "url": "https://example.com/cal/<token>.ics", "name": "Home", "color": "#9ece6a", "password": "" }
  ]
}
```

Recurring events (RRULE, EXDATE, moved occurrences) are expanded locally; the last good copy of each feed is cached, so the calendar works offline. Optional `"web"` sets the page the calendar icon opens.

## On this day (DiscoDrive)

The widget connects to DiscoDrive as a separate device. Click **Connect** on the card, approve the code in the browser that opens, and the photos start rotating. Revoke it any time in DiscoDrive → Devices.

The server is taken from the DiscoDrive desktop app if it is installed; otherwise set it in `~/.config/omarchy/desktop-widgets/photos.json`: `{"server": "https://your-server", "max": 60}`.

Click the left or right third of the photo to go back or forward, the middle to open Memories in the browser. Hovering pauses the slideshow.

## Use them in the notification center too

```sh
cd ~/.config/omarchy/notification-center/widgets
ln -s ~/.config/omarchy/plugins/kosmosoid.desktop-widgets/widgets/*.qml .
```

(`KLang.qml` is a shared part, not a widget; it has to sit next to the others.) If the shell was already running, restart it once: `omarchy-restart-shell`.

## Writing your own

A widget is a QML `Item` with an optional `title`, `detail` and `titleClicked()`. It gets a `center` object: `opened` (true while the card is visible — poll only then), `foreground`, `accent`, `fontFamily`, `textFamily`, `openUrl(url)`. Save the file and the card reloads.

## Privacy

Everything runs locally. Weather calls Open-Meteo with your coordinates; the calendar fetches only the feeds you list; the photos widget talks only to your DiscoDrive server and keeps previews in `~/.cache/omarchy-desktop-widgets`. The device token is stored with 0600 permissions in `~/.local/state/omarchy-desktop-widgets`.

## License

MIT
