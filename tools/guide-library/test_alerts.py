#!/usr/bin/env python3
"""Runs the real lookup service's alerts against a stand-in for Sentry on this computer. No network, nothing spent."""
import gzip, http.server, json, os, tempfile, threading, time, urllib.error

got = []
class Sentry(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        b = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.headers.get("Content-Encoding") == "gzip": b = gzip.decompress(b)
        lines = b.decode().splitlines()
        got.extend((json.loads(h)["type"], json.loads(x)) for h, x in zip(lines[1::2], lines[2::2]))
        self.send_response(200); self.end_headers(); self.wfile.write(b"{}")
    def log_message(self, *_): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Sentry); threading.Thread(target=server.serve_forever, daemon=True).start()
SECRET = "-".join(["hidden", "value"])      # never written out here, as alerts quote the lines of code around an error
os.environ.pop("ON_SERVER", None)
os.environ.update(SUPABASE_URL="http://database.invalid", SUPABASE_PUBLIC_KEY="public", SERVICE_TOKEN=SECRET, DAILY_LIMIT_DOLLARS="5", PERPLEXITY_API_KEY=SECRET)
import alerts, common, lookup_service as L

calls, total = [], [0.0]
def db(name, wait=30, **args):
    calls.append((name, args))
    if name == "service_spend": total[0] += args["p_dollars"]; return total[0]
L.db = db; L.stop.wait = lambda *_: True
common.spend = lambda x=0.0: 0.0
def events():
    alerts.flush(); time.sleep(.2); e = [x for t, x in got if t == "event"]; got.clear(); return e
title = lambda e: e.get("message") or (e.get("logentry") or {}).get("message") or e["exception"]["values"][-1]["type"]

alerts.problem("before it's switched on"); assert not events()                                  # off without a DSN
assert alerts.start(f"http://key@127.0.0.1:{server.server_port}/1", os.environ["SUPABASE_URL"])

def spent_today(x): total[0] = x; L.sync(); [L.watch_budget() for _ in range(5)]; return [title(e) for e in events()]
assert spent_today(1) == []
assert spent_today(3.2) == ["Car lookups have used 75% of the daily budget"]
assert L.paused() is None
assert spent_today(4.2) == ["Car lookups paused: the daily budget ran out"] and L.paused() == "daily_limit"
assert spent_today(4.5) == []                                                                   # still paused: no more alerts
assert spent_today(0) == []                                                                     # a new day
alerts._sent.clear(); total[0] = 4.5; L.sync(); L.watch_budget(); e = events(); assert len(e) == 1 and len(e[0]["fingerprint"]) == 3, e

job = {"car_key": "2018-subaru-outback", "year": 2018, "make": "Subaru", "model": "Outback", "engine": "", "attempts": 2, "requested_at": None}
total[0] = 0; L.sync()
def broken(_): key = SECRET; raise ValueError("the guide could not be read")
L.F.schedule = broken; L.car(job); L.car(job); L.car(job | {"car_key": "2020-subaru-forester"})
e = events(); assert [title(x) for x in e] == ["A car lookup was given up on: 2018-subaru-outback", "A car lookup was given up on: 2020-subaru-forester"], e
assert e[0]["exception"]["values"][0]["stacktrace"]["frames"] and e[0]["contexts"]["details"]["error"]
assert SECRET not in json.dumps(e), "a key was sent"
L.car(job | {"make": "Lada"}); assert [title(x) for x in events()] == ["A carmaker we don't cover was asked for: 2018-subaru-outback"]

common.cap[0] = 5; common.on_refused[0] = lambda why: alerts.problem("The AI service refused or didn't answer", why=why)
def refuse(*_, **__): raise urllib.error.HTTPError("x", 402, "no credit", {}, __import__("io").BytesIO(b"no credit"))
common.urllib.request.urlopen, real = refuse, common.urllib.request.urlopen
try: common.post("https://ai.invalid", {})
except RuntimeError: pass
common.urllib.request.urlopen = real
assert [title(x) for x in events()] == ["The AI service refused or didn't answer"]

alerts.alive(); alerts.flush(); time.sleep(.2); assert any(t == "check_in" and x["monitor_slug"] == "car-lookups" for t, x in got)
alerts.start(f"http://key@127.0.0.1:1/1", "https://nlugowdxamlfrfyfygjd.supabase.co"); alerts._sent.clear(); alerts.problem("Sentry is down"); alerts.flush(1)   # must not raise
print("All passed")
