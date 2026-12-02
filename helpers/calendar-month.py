#!/usr/bin/env python3
"""Calendar events for an arbitrary window, for the month-grid widget.

  calendar-month.py --from 2026-11-30 --days 42 [--lang en]

Parsing, recurrences, cache and settings are shared with calendar-agenda.py, loaded as a module.
Output: {"from", "days", "events": [...], "errors", "web", "calendars"}.
"""
import datetime as dt, importlib.util, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("dd_agenda", os.path.join(HERE, "calendar-agenda.py"))
A = importlib.util.module_from_spec(spec)
spec.loader.exec_module(A)


def arg(name, default):
    if name in sys.argv:
        i = sys.argv.index(name)
        if i + 1 < len(sys.argv):
            return sys.argv[i + 1]
    return default


def main():
    A.LANG = arg("--lang", "ru")
    T = A.T
    LOCAL = A.LOCAL
    today = dt.datetime.now(LOCAL).date()
    first = dt.date.fromisoformat(arg("--from", today.isoformat()))
    days = max(1, min(400, int(arg("--days", "42"))))
    wstart = dt.datetime.combine(first, dt.time(0), LOCAL)
    wend = wstart + dt.timedelta(days=days)
    out = {"from": first.isoformat(), "days": days, "events": [], "errors": [], "web": "", "calendars": []}
    try:
        with open(A.CONFIG, encoding="utf-8") as f:
            cfg = json.load(f)
    except FileNotFoundError:
        out["setup"] = True
        out["config"] = A.CONFIG
        print(json.dumps(out, ensure_ascii=False))
        return
    except Exception as e:
        out["errors"].append("calendar.json: %s" % e)
        print(json.dumps(out, ensure_ascii=False))
        return
    palette = ["#7aa2f7", "#9ece6a", "#e0af68", "#bb9af7", "#f7768e", "#7dcfff"]
    for i, feed in enumerate(cfg.get("feeds", [])):
        ics, err = A.fetch(feed)
        label = feed.get("name") or (A.calendar_name(ics) if ics else "") or T("Календарь %d", "Calendar %d") % (i + 1)
        color = feed.get("color") or palette[i % len(palette)]
        out["calendars"].append({"name": label, "color": color})
        if err:
            out["errors"].append("%s: %s" % (label, err))
        if not ics:
            continue
        try:
            for ev in A.expand(ics, wstart, wend):
                ev["calendar"] = label
                ev["color"] = color
                out["events"].append(ev)
        except Exception as e:
            out["errors"].append(("%s: " + T("не разобрать ICS (%s)", "cannot read the ICS (%s)")) % (label, e))
        if not out["web"]:
            m = re.match(r"(?:https|webcal)://([^/]+)/", feed.get("url", ""))
            if m:
                out["web"] = "https://%s/app/calendar" % m.group(1)
    out["web"] = cfg.get("web", out["web"])
    out["events"].sort(key=lambda e: (e["start"], not e["allDay"], e["title"]))
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
