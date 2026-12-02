#!/usr/bin/env python3
"""Agenda from ICS calendar feeds (DiscoDrive subscription links or any other ICS URL).

Expands recurrences (RRULE, EXDATE, RECURRENCE-ID) and prints the next days' events as JSON.
Standard library only.

Settings: ~/.config/omarchy/desktop-widgets/calendar.json
  {"days": 7, "feeds": [{"url": "https://.../cal/<token>.ics", "name": "Work", "color": "#7aa2f7", "password": ""}]}
Last good answers are cached in ~/.cache/omarchy-desktop-widgets/calendar/ and shown when offline.
"""
import base64, datetime as dt, hashlib, json, os, re, sys, urllib.request, urllib.error
from zoneinfo import ZoneInfo

CONFIG = os.path.expanduser("~/.config/omarchy/desktop-widgets/calendar.json")
CACHE = os.path.expanduser("~/.cache/omarchy-desktop-widgets/calendar")
LOCAL = dt.datetime.now().astimezone().tzinfo
MAX_STEPS = 5000
LANG = "ru"  # --lang en | ru


def T(ru, en):
    return ru if LANG == "ru" else en
WEEKDAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]


# ---------- ICS ----------
def unfold(text):
    out = []
    for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if line[:1] in (" ", "\t") and out:
            out[-1] += line[1:]
        elif line:
            out.append(line)
    return out


def parse_line(line):
    m = re.match(r"([^:;]+)((?:;[^:;=]+=(?:\"[^\"]*\"|[^:;]*))*):(.*)", line)
    if not m:
        return None
    name, rawparams, value = m.group(1).upper(), m.group(2), m.group(3)
    params = {}
    for p in re.findall(r";([^:;=]+)=(\"[^\"]*\"|[^:;]*)", rawparams):
        params[p[0].upper()] = p[1].strip('"')
    return name, params, value


def text_value(v):
    return re.sub(r"\\([\\;,nN])", lambda m: "\n" if m.group(1) in "nN" else m.group(1), v)


def events_of(ics):
    """VEVENTs as lists of (name, params, value); nested VALARMs are skipped."""
    events, cur, depth = [], None, 0
    for line in unfold(ics):
        p = parse_line(line)
        if not p:
            continue
        name, params, value = p
        if name == "BEGIN":
            if value.upper() == "VEVENT" and cur is None:
                cur, depth = [], 0
            elif cur is not None:
                depth += 1
            continue
        if name == "END":
            if cur is not None:
                if depth == 0 and value.upper() == "VEVENT":
                    events.append(cur)
                    cur = None
                else:
                    depth -= 1
            continue
        if cur is not None and depth == 0:
            cur.append((name, params, value))
    return events


def zone(tzid):
    if not tzid:
        return LOCAL
    try:
        return ZoneInfo(tzid)
    except Exception:
        return LOCAL


def parse_dt(value, params):
    """-> (datetime aware | date, all_day)"""
    value = value.strip()
    if params.get("VALUE", "").upper() == "DATE" or re.fullmatch(r"\d{8}", value):
        return dt.date(int(value[:4]), int(value[4:6]), int(value[6:8])), True
    m = re.fullmatch(r"(\d{8})T(\d{6})(Z?)", value)
    if not m:
        raise ValueError("bad date " + value)
    d = dt.datetime.strptime(m.group(1) + m.group(2), "%Y%m%d%H%M%S")
    if m.group(3):
        return d.replace(tzinfo=dt.timezone.utc), False
    return d.replace(tzinfo=zone(params.get("TZID"))), False


def parse_duration(v):
    m = re.fullmatch(r"([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?", v.strip())
    if not m:
        return None
    sign = -1 if m.group(1) == "-" else 1
    w, d, h, mi, s = (int(x or 0) for x in m.groups()[1:])
    return sign * dt.timedelta(weeks=w, days=d, hours=h, minutes=mi, seconds=s)


# ---------- recurrence ----------
def add_months(d, n):
    y, m = divmod(d.month - 1 + n, 12)
    return y + d.year, m + 1


def month_days(y, m):
    return (dt.date(y + (m == 12), m % 12 + 1, 1) - dt.date(y, m, 1)).days


def nth_weekdays(y, m, byday):
    """BYDAY within a month: MO, 1MO, -1FR -> list of days of the month."""
    n = month_days(y, m)
    out = []
    for item in byday:
        mm = re.fullmatch(r"([+-]?\d+)?(MO|TU|WE|TH|FR|SA|SU)", item)
        if not mm:
            continue
        wd = WEEKDAYS.index(mm.group(2))
        days = [d for d in range(1, n + 1) if dt.date(y, m, d).weekday() == wd]
        if mm.group(1):
            k = int(mm.group(1))
            if -len(days) <= k <= len(days) and k != 0:
                out.append(days[k - 1] if k > 0 else days[k])
        else:
            out += days
    return out


def occurrences(start, rule, until_limit):
    """Occurrence starts (including start) up to until_limit; start is a date or an aware datetime."""
    r = dict(kv.split("=", 1) for kv in rule.upper().split(";") if "=" in kv)
    freq = r.get("FREQ")
    interval = max(1, int(r.get("INTERVAL", "1")))
    count = int(r["COUNT"]) if "COUNT" in r else None
    until = None
    if "UNTIL" in r:
        u, _ = parse_dt(r["UNTIL"], {})
        if isinstance(start, dt.datetime) and not isinstance(u, dt.datetime):
            u = dt.datetime.combine(u, dt.time(23, 59, 59), start.tzinfo)
        elif not isinstance(start, dt.datetime) and isinstance(u, dt.datetime):
            u = u.astimezone(LOCAL).date()
        until = u
    byday = [x for x in r.get("BYDAY", "").split(",") if x]
    bymonthday = [int(x) for x in r.get("BYMONTHDAY", "").split(",") if x]
    bymonth = [int(x) for x in r.get("BYMONTH", "").split(",") if x]
    is_dt = isinstance(start, dt.datetime)
    sdate = start.date() if is_dt else start

    def at(d):
        if not is_dt:
            return d
        # keep the event's local wall time (across DST changes too)
        return dt.datetime.combine(d, start.timetz().replace(tzinfo=None), start.tzinfo)

    emitted = 0
    for step in range(MAX_STEPS):
        if freq == "DAILY":
            cands = [sdate + dt.timedelta(days=step * interval)]
        elif freq == "WEEKLY":
            week0 = sdate - dt.timedelta(days=sdate.weekday()) + dt.timedelta(weeks=step * interval)
            wds = [WEEKDAYS.index(re.sub(r"[^A-Z]", "", b)) for b in byday] or [sdate.weekday()]
            cands = sorted(week0 + dt.timedelta(days=w) for w in set(wds))
        elif freq == "MONTHLY":
            y, m = add_months(sdate, step * interval)
            if byday:
                days = nth_weekdays(y, m, byday)
            else:
                n = month_days(y, m)
                days = [(d if d > 0 else n + 1 + d) for d in (bymonthday or [sdate.day])]
                days = [d for d in days if 1 <= d <= n]
            cands = sorted(dt.date(y, m, d) for d in set(days))
        elif freq == "YEARLY":
            y = sdate.year + step * interval
            months = bymonth or [sdate.month]
            cands = []
            for m in months:
                if byday:
                    cands += [dt.date(y, m, d) for d in nth_weekdays(y, m, byday)]
                elif sdate.day <= month_days(y, m):
                    cands.append(dt.date(y, m, sdate.day))
            cands.sort()
        else:
            yield start
            return
        for d in cands:
            if d < sdate:
                continue
            if bymonth and freq != "YEARLY" and d.month not in bymonth:
                continue
            occ = at(d)
            if until is not None and occ > until:
                return
            if count is not None and emitted >= count:
                return
            if occ > until_limit:
                return
            emitted += 1
            yield occ


# ---------- expanding events ----------
def as_local(x):
    return x.astimezone(LOCAL) if isinstance(x, dt.datetime) else x


def expand(ics, wstart, wend):
    """Events overlapping the window [wstart, wend) (aware datetimes)."""
    masters, overrides = [], {}
    for props in events_of(ics):
        ev = {}
        for name, params, value in props:
            ev.setdefault(name, []).append((params, value))
        if "DTSTART" not in ev:
            continue
        if "RECURRENCE-ID" in ev:
            rp, rv = ev["RECURRENCE-ID"][0]
            rid, _ = parse_dt(rv, rp)
            uid = ev.get("UID", [({}, "")])[0][1]
            overrides[(uid, key_of(rid))] = ev
        else:
            masters.append(ev)

    out = []

    def emit(ev, start, end, all_day):
        status = ev.get("STATUS", [({}, "")])[0][1].upper()
        if status == "CANCELLED":
            return
        s = to_dt(start).astimezone(LOCAL)
        e = to_dt(end).astimezone(LOCAL)
        if e <= wstart or s >= wend:
            return
        title = text_value(ev.get("SUMMARY", [({}, "")])[0][1])
        out.append({
            "day": max(s, wstart).date().isoformat(),
            "title": (T("Занят", "Busy") if title == "Busy" else title) or T("(без названия)", "(untitled)"),
            "location": text_value(ev.get("LOCATION", [({}, "")])[0][1]),
            "allDay": all_day,
            "start": s.isoformat(),
            "end": e.isoformat(),
        })

    for ev in masters:
        sp, sv = ev["DTSTART"][0]
        start, all_day = parse_dt(sv, sp)
        if "DTEND" in ev:
            ep, evv = ev["DTEND"][0]
            end, _ = parse_dt(evv, ep)
            length = to_dt(end) - to_dt(start)
        elif "DURATION" in ev:
            length = parse_duration(ev["DURATION"][0][1]) or dt.timedelta(0)
        else:
            length = dt.timedelta(days=1) if all_day else dt.timedelta(0)
        if all_day:
            length = dt.timedelta(days=max(1, round(length.total_seconds() / 86400)))
        uid = ev.get("UID", [({}, "")])[0][1]
        ex = set()
        for p, v in ev.get("EXDATE", []):
            for part in v.split(","):
                try:
                    ex.add(key_of(parse_dt(part, p)[0]))
                except ValueError:
                    pass
        starts = []
        limit = wend if isinstance(start, dt.datetime) else wend.astimezone(LOCAL).date()
        if "RRULE" in ev:
            starts = list(occurrences(start, ev["RRULE"][0][1], limit))
        else:
            starts = [start]
        for p, v in ev.get("RDATE", []):
            for part in v.split(","):
                try:
                    starts.append(parse_dt(part, p)[0])
                except ValueError:
                    pass
        for occ in starts:
            k = key_of(occ)
            if k in ex:
                continue
            ov = overrides.pop((uid, k), None)
            if ov is not None:
                op, ovv = ov["DTSTART"][0]
                os_, oad = parse_dt(ovv, op)
                if "DTEND" in ov:
                    oe = parse_dt(*reversed(ov["DTEND"][0]))[0]
                elif "DURATION" in ov:
                    oe = to_dt(os_) + (parse_duration(ov["DURATION"][0][1]) or dt.timedelta(0))
                else:
                    oe = to_dt(os_) + length
                emit(ov, os_, oe, oad)
            else:
                emit(ev, occ, to_dt(occ) + length, all_day)
    # moved occurrences whose original date is outside the window but the new one is inside
    for ov in overrides.values():
        op, ovv = ov["DTSTART"][0]
        os_, oad = parse_dt(ovv, op)
        if "DTEND" in ov:
            oe = parse_dt(*reversed(ov["DTEND"][0]))[0]
        else:
            oe = to_dt(os_) + (parse_duration(ov.get("DURATION", [({}, "PT0S")])[0][1]) or dt.timedelta(0))
        emit(ov, os_, oe, oad)
    return out


def to_dt(x):
    if isinstance(x, dt.datetime):
        return x
    return dt.datetime.combine(x, dt.time(0), LOCAL)


def key_of(x):
    if isinstance(x, dt.datetime):
        return x.astimezone(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    return x.strftime("%Y%m%d")


# ---------- network and cache ----------
def fetch(feed):
    url = feed["url"].strip()
    if url.startswith("webcal://"):
        url = "https://" + url[len("webcal://"):]
    os.makedirs(CACHE, mode=0o700, exist_ok=True)
    name = hashlib.sha256(url.encode()).hexdigest()[:16]
    body_path, etag_path = os.path.join(CACHE, name + ".ics"), os.path.join(CACHE, name + ".etag")
    if url.startswith("file://") or url.startswith("/"):
        with open(url[7:] if url.startswith("file://") else url, encoding="utf-8") as f:
            return f.read(), None
    req = urllib.request.Request(url, headers={"User-Agent": "omarchy-desktop-widgets/0.1"})
    if feed.get("password"):
        tok = base64.b64encode((":" + feed["password"]).encode()).decode()
        req.add_header("Authorization", "Basic " + tok)
    if os.path.exists(body_path) and os.path.exists(etag_path):
        req.add_header("If-None-Match", open(etag_path).read().strip())
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            body = resp.read().decode("utf-8", "replace")
            tmp = body_path + ".tmp"
            with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
                f.write(body)
            os.replace(tmp, body_path)
            if resp.headers.get("ETag"):
                with open(etag_path, "w") as f:
                    f.write(resp.headers["ETag"])
            return body, None
    except urllib.error.HTTPError as e:
        if e.code == 304 and os.path.exists(body_path):
            return open(body_path, encoding="utf-8").read(), None
        err = {401: T("нужен пароль ссылки", "the link needs a password"), 404: T("ссылка отозвана или неверна", "the link was revoked or is wrong"),
               429: T("слишком много попыток", "too many attempts")}.get(e.code, "HTTP %d" % e.code)
    except Exception as e:
        err = T("нет связи (%s)", "offline (%s)") % e.__class__.__name__
    if os.path.exists(body_path):
        return open(body_path, encoding="utf-8").read(), err + T(", показан кэш", ", showing the cached copy")
    return None, err


def calendar_name(ics):
    for line in unfold(ics):
        if line.upper().startswith("X-WR-CALNAME"):
            return text_value(line.split(":", 1)[1])
    return ""


def main():
    global LANG
    if "--lang" in sys.argv and sys.argv.index("--lang") + 1 < len(sys.argv):
        LANG = sys.argv[sys.argv.index("--lang") + 1]
    try:
        with open(CONFIG, encoding="utf-8") as f:
            cfg = json.load(f)
    except FileNotFoundError:
        print(json.dumps({"setup": True, "config": CONFIG, "events": []}, ensure_ascii=False))
        return
    except Exception as e:
        print(json.dumps({"errors": ["calendar.json: %s" % e], "events": []}, ensure_ascii=False))
        return
    days = int(cfg.get("days", 7))
    today = dt.datetime.now(LOCAL).replace(hour=0, minute=0, second=0, microsecond=0)
    wstart, wend = today, today + dt.timedelta(days=days)
    events, errors = [], []
    palette = ["#7aa2f7", "#9ece6a", "#e0af68", "#bb9af7", "#f7768e", "#7dcfff"]
    for i, feed in enumerate(cfg.get("feeds", [])):
        ics, err = fetch(feed)
        label = feed.get("name") or (calendar_name(ics) if ics else "") or T("Календарь %d", "Calendar %d") % (i + 1)
        if err:
            errors.append("%s: %s" % (label, err))
        if not ics:
            continue
        try:
            for ev in expand(ics, wstart, wend):
                ev["calendar"] = label
                ev["color"] = feed.get("color") or palette[i % len(palette)]
                events.append(ev)
        except Exception as e:
            errors.append(("%s: " + T("не разобрать ICS (%s)", "cannot read the ICS (%s)")) % (label, e))
    events.sort(key=lambda e: (e["day"], not e["allDay"], e["start"], e["title"]))
    web = ""
    for feed in cfg.get("feeds", []):
        m = re.match(r"(?:https|webcal)://([^/]+)/", feed.get("url", ""))
        if m:
            web = "https://%s/app/calendar" % m.group(1)
            break
    print(json.dumps({"events": events, "errors": errors, "days": days, "web": cfg.get("web", web),
                      "today": today.date().isoformat()}, ensure_ascii=False))


if __name__ == "__main__":
    main()
