#!/usr/bin/env python3
"""DiscoDrive "On this day" photos for the widget.

  discodrive-photos.py status       is the device connected
  discodrive-photos.py pair-start   start pairing: a code and a link to approve it
  discodrive-photos.py pair-wait    wait for approval (up to 10 minutes), save the token
  discodrive-photos.py today        today's memories: previews are downloaded to the cache
  discodrive-photos.py unpair       forget the token (revoke the device in DiscoDrive -> Devices)

Settings (optional): ~/.config/omarchy/desktop-widgets/photos.json
  {"server": "https://...", "max": 60}
Device token: ~/.local/state/omarchy-desktop-widgets/discodrive-token (0600). Standard library only.
"""
import datetime as dt, json, os, re, sys, time, urllib.request, urllib.error

HOME = os.path.expanduser("~")
CONFIG = os.path.join(HOME, ".config/omarchy/desktop-widgets/photos.json")
STATE = os.path.join(HOME, ".local/state/omarchy-desktop-widgets")
CACHE = os.path.join(HOME, ".cache/omarchy-desktop-widgets/photos")
TOKEN = os.path.join(STATE, "discodrive-token")
PENDING = os.path.join(STATE, "discodrive-pairing.json")
UA = "omarchy-desktop-widgets/0.1"
DEVICE_NAME = "Omarchy · On this day"
LANG = "ru"


def T(ru, en):
    return ru if LANG == "ru" else en


def out(obj):
    print(json.dumps(obj, ensure_ascii=False))


def load_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return None


def server():
    cfg = load_json(CONFIG) or {}
    if cfg.get("server"):
        return cfg["server"].rstrip("/")
    # the same server as the DiscoDrive desktop app or the calendar feeds
    app = load_json(os.path.join(HOME, ".config/discodrive/desktop/config.json")) or {}
    if app.get("server_url"):
        return app["server_url"].rstrip("/")
    cal = load_json(os.path.join(HOME, ".config/omarchy/desktop-widgets/calendar.json")) or {}
    for feed in cal.get("feeds", []):
        m = re.match(r"(?:https|webcal)://([^/]+)/", feed.get("url", ""))
        if m:
            return "https://" + m.group(1)
    return ""


def write_secret(path, text):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = path + ".tmp"
    with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def request(method, url, body=None, token=None, timeout=15):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers={"User-Agent": UA})
    if data is not None:
        req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    return urllib.request.urlopen(req, timeout=timeout)


def call(method, url, body=None, token=None):
    try:
        with request(method, url, body, token) as r:
            return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read() or b"null")
        except Exception:
            return e.code, None


# ---------- pairing ----------
def cmd_status():
    out({"paired": os.path.exists(TOKEN), "server": server()})


def cmd_pair_start():
    srv = server()
    if not srv:
        out({"error": T("не знаю адрес сервера: добавь \"server\" в ", "unknown server: add \"server\" to ") + CONFIG})
        return
    code, res = call("POST", srv + "/pair/init", {"name": DEVICE_NAME})
    if code != 201 or not res:
        out({"error": T("сервер не начал подключение (HTTP %d)", "the server did not start pairing (HTTP %d)") % code})
        return
    write_secret(PENDING, json.dumps({"device_code": res["device_code"], "interval": res.get("interval", 2),
                                      "expires": time.time() + res.get("expires_in", 600)}))
    out({"code": res["user_code"], "url": srv + res["verification_uri"], "expires_in": res.get("expires_in", 600)})


def cmd_pair_wait():
    srv, p = server(), load_json(PENDING)
    if not p:
        out({"status": "none"})
        return
    while time.time() < p["expires"]:
        code, res = call("POST", srv + "/pair/token", {"device_code": p["device_code"]})
        status = (res or {}).get("status")
        if code == 200 and status == "approved" and res.get("device_token"):
            write_secret(TOKEN, res["device_token"])
            os.remove(PENDING)
            out({"status": "approved"})
            return
        if code == 410 or status in ("expired", "consumed", "denied", "rejected"):
            break
        time.sleep(max(2, int(p.get("interval", 2))))
    if os.path.exists(PENDING):
        os.remove(PENDING)
    out({"status": "expired"})


def cmd_unpair():
    for path in (TOKEN, PENDING):
        if os.path.exists(path):
            os.remove(path)
    out({"paired": False})


# ---------- memories ----------
def cmd_today():
    srv = server()
    if not os.path.exists(TOKEN):
        out({"paired": False, "server": srv})
        return
    cfg = load_json(CONFIG) or {}
    limit = int(cfg.get("max", 60))
    today = dt.date.today()
    result = {"paired": True, "date": today.isoformat(), "items": [], "web": srv + "/app/photos?tab=memories"}
    try:
        code, res = call("POST", srv + "/auth/device/token", {"device_token": open(TOKEN).read().strip()})
        if code == 401:
            result.update(paired=False, error=T("устройство отозвано — подключи заново", "the device was revoked — connect again"))
            os.remove(TOKEN)
            out(result)
            return
        if code != 200:
            raise RuntimeError(T("вход: HTTP %d", "sign-in: HTTP %d") % code)
        jwt = res["token"]
        code, groups = call("GET", srv + "/me/photos/v1/on-this-day?date=" + today.strftime("%m-%d"), token=jwt)
        if code != 200:
            raise RuntimeError(T("подборка: HTTP %d", "memories: HTTP %d") % code)
    except Exception as e:
        result["error"] = T("нет связи с DiscoDrive (%s)", "cannot reach DiscoDrive (%s)") % (e if isinstance(e, RuntimeError) else e.__class__.__name__)
        result["items"] = cached_items(today)
        out(result)
        return

    os.makedirs(CACHE, mode=0o700, exist_ok=True)
    keep = set()
    for g in groups or []:
        for a in g.get("assets", []):
            if len(result["items"]) >= limit:
                break
            name = "%s-%s" % (a["id"], a.get("thumb", "x"))
            path = next((os.path.join(CACHE, f) for f in os.listdir(CACHE) if f.startswith(name + ".")), None)
            if not path:
                try:
                    with request("GET", "%s/me/photos/v1/assets/%s/preview" % (srv, a["id"]), token=jwt, timeout=30) as r:
                        ctype = r.headers.get("Content-Type", "image/jpeg")
                        ext = {"image/webp": "webp", "image/png": "png", "image/avif": "avif"}.get(ctype.split(";")[0], "jpg")
                        path = os.path.join(CACHE, name + "." + ext)
                        tmp = path + ".part"
                        with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
                            f.write(r.read())
                        os.replace(tmp, path)
                except Exception:
                    continue
            keep.add(os.path.basename(path))
            result["items"].append({"id": a["id"], "file": path, "year": g.get("year"), "takenAt": a.get("takenAt"),
                                    "place": a.get("place") or "", "kind": a.get("kind", "photo"),
                                    "w": a.get("w"), "h": a.get("h")})
    # drop everything that is not in today's memories
    for f in os.listdir(CACHE):
        if f not in keep and f != "today.json":
            try:
                os.remove(os.path.join(CACHE, f))
            except OSError:
                pass
    write_secret(os.path.join(CACHE, "today.json"), json.dumps({"date": today.isoformat(), "items": result["items"]}, ensure_ascii=False))
    out(result)


def cached_items(today):
    c = load_json(os.path.join(CACHE, "today.json")) or {}
    if c.get("date") != today.isoformat():
        return []
    return [i for i in c.get("items", []) if os.path.exists(i["file"])]


if __name__ == "__main__":
    if "--lang" in sys.argv and sys.argv.index("--lang") + 1 < len(sys.argv):
        i = sys.argv.index("--lang")
        LANG = sys.argv[i + 1]
        del sys.argv[i:i + 2]
    cmd = sys.argv[1] if len(sys.argv) > 1 else "today"
    {"status": cmd_status, "pair-start": cmd_pair_start, "pair-wait": cmd_pair_wait,
     "today": cmd_today, "unpair": cmd_unpair}.get(cmd, cmd_today)()
