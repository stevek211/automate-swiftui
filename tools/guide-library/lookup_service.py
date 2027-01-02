#!/usr/bin/env python3
"""Looks up new cars the app asks for and saves them in the database. Runs until stopped (Ctrl-C).

  On a Mac: start-lookups.command, with the settings in service.env (not committed).
  On a server: the Dockerfile, with the same settings as environment variables. See RAILWAY.md.

Never spends more than the daily limit: a new car is only started while at least $1 of today's limit is left, and every paid
question checks the limit first. Cars asked for after that wait until tomorrow.
"""
import datetime, fcntl, json, os, re, shutil, signal, sys, threading, time, traceback, urllib.error, urllib.request
import alerts
import check_schedule
import common
import build_guides as B
import find_guide as G
import find_schedule as F

HERE = common.HERE
BASE = os.path.join(common.WORK, "service"); os.makedirs(BASE, exist_ok=True)
SETTINGS, FILE = ("SUPABASE_URL", "SUPABASE_PUBLIC_KEY", "SERVICE_TOKEN", "DAILY_LIMIT_DOLLARS"), os.path.join(HERE, "service.env")
CFG = dict(l.strip().split("=", 1) for l in open(FILE) if "=" in l and not l.startswith("#")) if os.path.exists(FILE) else {}
CFG.update({k: os.environ[k].strip() for k in SETTINGS + ("SENTRY_DSN",) if os.environ.get(k, "").strip()})
SERVER = os.environ.get("ON_SERVER") == "1"          # set by the Dockerfile: downloads are thrown away after each car, errors go to the log
if gone := [k for k in SETTINGS if not CFG.get(k)] + ["PERPLEXITY_API_KEY"] * (SERVER and not os.environ.get("PERPLEXITY_API_KEY", "").strip()):
    raise SystemExit("Missing settings: " + ", ".join(gone))
LIMIT, ROOM = float(CFG["DAILY_LIMIT_DOLLARS"]), 1.0
MAKES = {re.sub(r"\W", "", m).lower(): m for m in common.DOM} | {"vw": "Volkswagen", "mercedes": "Mercedes-Benz", "chevy": "Chevrolet"}
stop = threading.Event()
SYNC, unsent, now_on = threading.Lock(), [0.0], [None]   # now_on: the car being looked up
say = lambda *a: print(datetime.datetime.now().strftime("%H:%M:%S"), *a, flush=True)


def db(name, wait=30, **args):
    q = urllib.request.Request(f"{CFG['SUPABASE_URL']}/rest/v1/rpc/{name}", json.dumps({"p_token": CFG["SERVICE_TOKEN"], **args}).encode(),
                               {"apikey": CFG["SUPABASE_PUBLIC_KEY"], "Content-Type": "application/json", "User-Agent": "guide-library"})
    with urllib.request.urlopen(q, timeout=wait) as r:
        t = r.read(); return json.loads(t) if t else None


def sync(x=0.0):
    """Adds what was spent to today's total in the database and sets how much more may be spent. If the database can't be
    reached the amount is sent later, and the last known limit stays in force."""
    with SYNC:
        unsent[0] += x
        total = float(db("service_spend", wait=10, p_dollars=round(unsent[0], 6))); unsent[0] = 0.0
        common.cap[0] = common.spend() + LIMIT - total


def spent(x):
    try: sync(x)
    except Exception as e: say(f"spending not recorded yet: {e!r}"[:200])


def left(): return common.cap[0] - common.spend()


def paused(): return "daily_limit" if left() < ROOM else None


spent_on, told = {"new cars": 0.0, "saved cars read again": 0.0}, {"low": False, "out": False}


def watch_budget():
    """One alert when three quarters of the day's budget is gone, and one when new cars have to wait until tomorrow."""
    if LIMIT <= ROOM: low = False
    else: low = LIMIT - left() >= .75 * (LIMIT - ROOM)
    out = paused() is not None
    facts = {"left today": f"${max(0, left()):.2f} of ${LIMIT:.2f}", **{f"spent on {k} since the service started": f"${v:.2f}" for k, v in spent_on.items()}}
    if out and not told["out"]:
        alerts.problem("Car lookups paused: the daily budget ran out", daily=True, **facts,
                       what_people_see="New cars say: Your schedule is on its way. Check back tomorrow.", fix="Raise DAILY_LIMIT_DOLLARS in Railway")
    elif low and not out and not told["low"]:
        alerts.problem("Car lookups have used 75% of the daily budget", level="warning", daily=True, **facts)
    told.update(low=low or out, out=out)


def label(o):
    """One engine, always written the same way: the text is part of what makes a saved car unique."""
    if o.get("fuel") == "electric": return "Electric"
    l, c = float(o["litres"]), int(o["cylinders"])
    if not (.6 <= l <= 9 and c in (2, 3, 4, 5, 6, 8, 10, 12, 16)): raise ValueError(o)
    return " ".join(x for x in (f"{l:.1f}L {c}-cylinder", "turbo" if o.get("turbo") else "", {"gas": "", "flex": "", "hybrid": "hybrid", "plug_in_hybrid": "plug-in hybrid", "diesel": "diesel"}[o["fuel"]]) if x)


def engines(j):
    q = f"""List every engine offered in the U.S. market {j['year']} {j['make']} {j['model']}, all trims. Treat a separately sold performance or hybrid version as this model only if its name is part of the name given.
Reply {{"engines":[{{"litres":2.0,"cylinders":4,"turbo":true,"fuel":"gas|flex|hybrid|plug_in_hybrid|diesel|electric"}}]}}. "turbo" is true for turbocharged or supercharged. A mild hybrid is "gas". Flex fuel versions of a gas engine are the same engine. If this model was not sold that year, reply {{"engines":[]}}."""
    out = []
    for o in common.ask(common.THIRD, q, "Reply with JSON only.", 2500)["engines"]:
        if (t := label(o)) not in out: out.append(t)
    db("service_save_engines", p_key=j["model_key"], p_options=out); say(f"engines: {j['year']} {j['make']} {j['model']}: {', '.join(out) or 'none found'}")


def timed(j, result, seconds, dollars, main=None, more=None):
    """Keeps how long this try took and what it cost. Only a record: if it can't be kept, the lookup carries on."""
    try:
        return db("service_timed", wait=10, p_key=j["car_key"], p_car=" ".join(str(j.get(x) or "") for x in ("year", "make", "model", "engine")).strip(), p_result=result,
                  p_requested_at=j.get("requested_at"), p_seconds=round(seconds, 1), p_dollars=round(dollars, 4), p_main=main, p_more=more,
                  p_reread=bool(j.get("reread")), p_attempt=j.get("attempts"))
    except Exception as e: say(f"{j['car_key']}: time not recorded: {e!r}"[:200])


def car(j):
    k = j["car_key"]; make = MAKES.get(re.sub(r"\W", "", j["make"]).lower())
    if not make: say(f"{k}: we don't know {j['make']}'s website"); alerts.problem("A carmaker we don't cover was asked for", level="warning", per=k); return db("service_not_saved", p_key=k, p_reason="make_not_covered", p_again=False)
    say(f"{k}: looking it up"); t, before, lost = time.time(), common.spend(), common.unanswered[0]
    common.WORK = os.path.join(BASE, k); common.LIBRARY = os.path.join(common.WORK, "library"); os.makedirs(common.LIBRARY, exist_ok=True)
    try:
        r = F.check(F.schedule({"year": j["year"], "make": make, "model": j["model"], "trim": "", "engine": j["engine"]}))
        if common.unanswered[0] != lost: raise RuntimeError("the AI service stopped answering during this lookup")
        if not j["engine"] and r["source"] == "carmaker": r["label"] = "Engine not confirmed, so some mileages may differ" + (f". {r['label']}" if r["label"] else "")
        json.dump(r, open(os.path.join(common.WORK, "result.json"), "w"), indent=1)
    except Exception as e:
        limit = left() <= 0; again = limit or j["attempts"] < 2
        open(os.path.join(common.WORK, "error.txt"), "a").write(traceback.format_exc())
        if SERVER: print(traceback.format_exc(), flush=True)
        if not limit: alerts.problem("A car lookup failed and will be tried again" if again else "A car lookup was given up on", level="warning" if again else "error", error=e, per=k, attempt=j["attempts"])
        say(f"{k}: not saved, {'will try again' if again else 'giving up'}: {e!r}"[:300])
        db("service_not_saved", p_key=k, p_reason="daily_limit" if limit else "lookup_failed", p_again=again)
        spent_on["saved cars read again" if j.get("reread") else "new cars"] += common.spend() - before
        timed(j, "daily_limit" if limit else "failed, will try again" if again else "failed", time.time() - t, common.spend() - before)
        return None if limit else stop.wait(15)
    db("service_save", p_key=k, p_source=r["source"], p_label=r["label"], p_guides=r.get("guides") or {}, p_services=r["services"], p_items=r.get("items") or [], p_format=F.I.FORMAT)
    took, cost, main, more = time.time() - t, common.spend() - before, sum(x["due"] == "miles" for x in r["services"].values()), len(r.get("items") or [])
    say(f"{k}: saved, {r['source']}, {main} mileages and {more} more items, {took:.0f}s, ${cost:.2f}. Left today: ${max(0, left()):.2f}")
    spent_on["saved cars read again" if j.get("reread") else "new cars"] += cost
    if r["source"] == "none": alerts.problem("No schedule was found for a car", level="warning", per=k)
    look_over(k, r)
    timed(j, r["source"], took, cost, main, more)


def look_over(k, r):
    """The schedule is saved either way. This only tells Steve when it looks wrong or isn't from the car's own guide."""
    try:
        found, guess = check_schedule.wrong(r), check_schedule.estimate(r)
        facts = {"source": r["source"], "label people see": r["label"] or "none", "guides": ", ".join((r.get("guides") or {}).values()) or "none"}
        if found:
            say(f"{k}: looks wrong: {'; '.join(found)}"[:1000])
            alerts.problem("A car's schedule looks wrong", level="warning", per=k, **{f"problem {n}": f for n, f in enumerate(found[:20], 1)}, problems=len(found), **facts)
        elif guess: alerts.problem("A car's schedule is only an estimate", level="info", per=k, why=guess, **facts)
    except Exception as e: say(f"{k}: couldn't be looked over: {e!r}"[:300]); alerts.problem("Finished schedules can't be checked", error=e)


def one_car(j):
    now_on[0] = j["car_key"]
    try: car(j)
    finally:
        now_on[0] = None
        if SERVER:      # small disk: start the next car clean
            shutil.rmtree(common.FILES, ignore_errors=True); os.makedirs(common.FILES, exist_ok=True)
            shutil.rmtree(os.path.join(HERE, "work", "web"), ignore_errors=True); G.LK.clear(); G._kia.cache_clear()


def finish(*_):
    """Asked to stop: hand back the car being looked up so it starts again right away, not after 30 minutes."""
    stop.set(); k = now_on[0]
    try:
        if k: db("service_not_saved", wait=5, p_key=k, p_reason="restarting", p_again=True); say(f"{k}: put back in the queue")
        if unsent[0]: sync()
    except Exception as e: say(f"while stopping: {e!r}"[:200])
    alerts.flush(); say("Stopped."); os._exit(0)


def forever(kind, work, pause):
    while not stop.is_set():
        try:
            j = None if paused() else db("service_next", p_kind=kind)
            if j: work(j)
            else: stop.wait(pause)
        except Exception as e:
            say(f"{kind}: {e!r}"[:300])
            if left() > 0: alerts.problem(f"The lookup service hit an error ({kind})", error=e)
            stop.wait(10)


def beat():
    failures = 0
    while not stop.is_set():
        try: sync(); db("service_beat", p_paused=paused()); failures = 0; watch_budget(); alerts.alive()
        except Exception as e:
            say(f"can't reach the database: {e!r}"[:200]); failures += 1
            if failures == 5: alerts.problem("The lookup service can't reach the database", error=e)     # about two minutes, not one dropped call
        stop.wait(25)


if __name__ == "__main__":
    lock = open(os.path.join(BASE, "running.lock"), "w")
    try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError: raise SystemExit("The lookup service is already running.")
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP): signal.signal(s, finish)
    alerts.start(CFG.get("SENTRY_DSN"), CFG["SUPABASE_URL"])
    common.on_refused[0] = lambda why: alerts.problem("The AI service refused or didn't answer", why=why)
    tries = 0
    while True:
        try: sync(); break
        except Exception as e:
            if getattr(e, "code", 0) in (400, 401, 403, 404):
                alerts.problem("The database refused the lookup service's settings", code=e.code); alerts.flush()
                raise SystemExit(f"The database refused the settings: {e.code} {e.read()[:200]}")
            tries += 1
            if tries == 5: alerts.problem("The lookup service can't reach the database", error=e)
            say(f"can't reach the database, trying again: {e!r}"[:200]); time.sleep(10)
    common.on_spend[0] = spent
    say(f"Ready. Left to spend today: ${max(0, left()):.2f} of ${LIMIT:.2f}. Press Ctrl-C to stop.")
    for a in ((beat,), (forever, "engines", engines, 2), (forever, "schedule", one_car, 3)): threading.Thread(target=a[0], args=a[1:], daemon=True).start()
    while True: time.sleep(1)
