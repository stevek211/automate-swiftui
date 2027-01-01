#!/usr/bin/env python3
"""One search per car: tries each source in order and labels the result.

  find_schedule.py cars.json --cap 20 --out work/run     one JSON per car in work/run/schedules

  carmaker        the carmaker's guide for this exact model year
  neighbor_year   the carmaker's guide for the year after and/or before; always an estimate
  dealers         dealer and repair sites that agree, seven main services only; not from the carmaker
  none            nothing found: no mileages at all
"""
import argparse, concurrent.futures as cf, datetime, json, os, re
import common
import build_guides as B
import find_unofficial as U
import read_items as I
from read_guide import S14

MAIN = ["engine_oil", "tire_rotation", "cabin_filter", "engine_air_filter", "spark_plugs", "coolant", "brake_inspection"]
LABEL = {"carmaker": None, "neighbor_year": "Estimate", "dealers": "Not from your carmaker", "none": None}
MISSING = "Some smaller items from the guide may be missing"          # the full list couldn't be finished or accounted for
KEEP = ("due", "first_miles", "every_miles", "one_time", "dashboard_reminder", "only_if_equipped", "basis")

# Every car with an engine needs oil changes, so every schedule gives a mileage for them. "basis" says where it comes from
# when the guide has no plain "change the oil every N miles":
#   guide_check  the guide says to check the oil life every N miles and change the oil if needed (GM)
#   guide_math   worked out from the guide: "every 2nd engine oil service (approx. 20,000 mi)" is every 10,000 (BMW, MINI)
#   years        the guides of the years around this one differ: the shorter one
#   typical      no source gives a number (Honda, Acura and others leave it to the dashboard): a usual mileage, never called the carmaker's
OIL_CHECK = re.compile(r"(?i)every [^.]{0,25}?(\d{1,2},\d{3}) ?mi\)?(?:(?!every [^.]{0,25}?\d,\d{3} ?mi).){0,420}?oil life percentage\. ?if needed, change engine oil")
OIL_NTH = re.compile(r"(?i)(\d{1,2})(?:st|nd|rd|th) engine oil service \(approx(?:imately|\.)? ?(\d{1,3},\d{3}) ?mi")
OIL_OK = range(3000, 20001)
TYPICAL_WITH_REMINDER, TYPICAL = 7500, 5000          # with no reminder known, err on the early side
EV = re.compile(r"^(tesla|rivian|lucid|polestar) |\b(leaf|ariya|bolt|mach-?e|lightning|ioniq (5|6|9)|ev6|ev9|id\.? ?4|id\.? ?buzz|bz4x|bz|solterra|lyriq|taycan|e-tron|i4|ix|i7|eq[abes]|prologue|(blazer|equinox|silverado|sierra|hummer) ev)\b")          # only used when we don't know the engine


def electric(c):
    e = (c.get("engine") or "").strip().lower()
    return e.startswith("electric") if e else bool(EV.search(f"{c.get('make', '')} {c.get('model', '')}".lower()))


def oil(c, services, text=""):
    """Makes sure the schedule has an oil change with a believable mileage. An electric car has none."""
    if electric(c): return {k: v for k, v in services.items() if k != "engine_oil"}
    o = services.get("engine_oil") or {}
    if o.get("due") == "miles" and o.get("every_miles") in OIL_OK and o.get("first_miles") in OIL_OK and not o.get("one_time"): return services
    num = lambda s: int(s.replace(",", "")); t = re.sub(r"\s+", " ", text)
    check = {num(m) for m in OIL_CHECK.findall(t)}; nth = {num(m) / int(k) for k, m in OIL_NTH.findall(t)}
    years = [y["every_miles"] for y in (o.get("years") or {}).values() if y.get("due") == "miles" and y.get("every_miles") in OIL_OK]
    if len(check) == 1 and check <= set(OIL_OK): n, basis, status = check.pop(), "guide_check", "from_guide"
    elif len(nth) == 1 and nth <= set(OIL_OK): n, basis, status = int(nth.pop()), "guide_math", "estimate"
    elif years: n, basis, status = min(years), "years", "estimate"
    else: n, basis, status = TYPICAL_WITH_REMINDER if o.get("due") == "dashboard_reminder" else TYPICAL, "typical", "typical"
    new = {**{k: v for k, v in o.items() if k not in ("one_time", "years", "sources")}, "due": "miles", "first_miles": n, "every_miles": n, "status": status, "basis": basis}
    if o.get("due") == "dashboard_reminder": new["dashboard_reminder"] = True
    return {**services, "engine_oil": new}


# Honda and Acura guides give no mileages for normal driving: the car's dashboard decides. These come from Honda and Acura dealers and
# car sites (RESULTS-HONDA.md). A service gets one mileage only where most sources agree; the rest get the range they give, never a mileage.
HONDA_MILES = {"engine_oil": 7500, "tire_rotation": 7500, "engine_air_filter": 30000, "spark_plugs": 100000, "coolant": 120000}
HONDA_ONCE = {"coolant"}          # sources agree on the first change only; its range is for the ones after that
HONDA_RANGE = {"engine_oil": [5000, 10000], "coolant": [50000, 60000], "transmission_fluid": [30000, 90000], "cabin_filter": [15000, 30000],
               "brake_inspection": [5000, 20000], "drive_belt": [15000, 100000], "differential_fluid": [15000, 60000], "timing_belt": [100000, 105000]}
V6 = re.compile(r"(?i)\bV-?6\b|\b6[- ]cyl")


def honda(c, services):
    """Adds those mileages and ranges to services the guide leaves to the dashboard. Whatever a guide states itself is never touched."""
    if c["make"] not in ("Honda", "Acura") or electric(c): return services
    out = {}
    for k, x in services.items():
        if x.get("due") == "dashboard_reminder" or (x.get("basis") == "typical" and x.get("dashboard_reminder")):
            x = dict(x)
            if k in HONDA_MILES:
                x.update(due="miles", first_miles=HONDA_MILES[k], every_miles=HONDA_MILES[k], status="typical", basis="typical", dashboard_reminder=True)
                if k in HONDA_ONCE: x["one_time"] = True
            if k in HONDA_RANGE and (k != "timing_belt" or V6.search(c.get("engine") or "")): x["range_miles"] = HONDA_RANGE[k]
        out[k] = x
    return out


def pages(d):
    """The guide's text, as saved when it was read."""
    for end in (".web.json", ".pdf.json"):
        f = f"{common.FILES}/{d['guide'].get('file_id')}{end}"
        if os.path.exists(f): return " ".join(json.load(open(f))["pages"])
    return ""


def guide(c):
    """The finished record for one car and year, or None when there is no usable guide. A passing fault is raised, never taken for 'no guide'."""
    s = B.slug(c); f = f"{common.LIBRARY}/{s}.json"
    for a in range(3):
        try:
            B.one(c, False); d = json.load(open(f))
            if d["status"] != "ok": return None
            sv = honda(c, oil(c, d["services"], pages(d))); return {**d, "services": sv, "items": I.with_oil(d["items"], sv)}
        except Exception as e:
            if "refusing to answer" in str(e): return None
            if a == 2 or "spending limit" in str(e): raise


def same_car(c, y):
    """With one neighboring year only, nothing can disagree with it: two AIs must both say the car did not change."""
    q = f"U.S. market: is the {y} {c['make']} {c['model']} the same generation as the {c['year']} {c['make']} {c['model']}, and was the {c['engine']} engine offered in both model years with the same engine family? If you are not sure, answer false. Reply {{\"same\": true|false, \"why\": \"one sentence\"}}"
    r = [common.ask(m, q, "Reply with JSON only.", 1500) for m in (common.READ_TEXT, common.THIRD)]
    return all(x.get("same") is True for x in r), [x.get("why") for x in r]


def neighbors(c):
    got = {}
    with cf.ThreadPoolExecutor(2) as ex:
        for y, d in zip((c["year"] + 1, c["year"] - 1), ex.map(guide, [{**c, "year": c["year"] + d} for d in (1, -1)])):
            if d: got[y] = d
    if not got: return None, {}
    note = {}
    if len(got) == 1:
        y = next(iter(got)); ok, note["same_car"] = same_car(c, y)
        if not ok: return None, {"rejected_year": y, **note}
    part = lambda x: {k: x[k] for k in KEEP if x.get(k) not in (None, False)}
    out = {}
    for k in S14:
        vs = [part(d["services"][k]) for d in got.values()]
        if all(v == vs[0] for v in vs): out[k] = {**vs[0], "status": "estimate"}
        else: out[k] = {"due": "unknown", "status": "years_disagree", "years": dict(zip(map(str, got), vs))}
    for k, x in out.items():          # "at least every 3 years", when every year's guide says it
        ms = [d["services"][k].get("at_least_every_months") for d in got.values()]
        if x["due"] == "dashboard_reminder" and all(ms): x["at_least_every_months"] = min(ms)
    out = honda(c, oil(c, out))
    its = I.agree([d["items"] for d in got.values()])
    return {"services": out, "items": I.with_oil(its, out), "complete": all(d["complete"] for d in got.values()), "guides": {str(y): d["guide"]["url"] for y, d in got.items()}}, note


def dealers(c):
    r = U.run(c); out = {k: {"due": "miles", "first_miles": v["first_miles"], "every_miles": v["every_miles"], "status": "unofficial", "sources": [x["url"] for x in v["sources"]]}
                         if (v := r["services"][k])["status"] == "unofficial" else {"due": "unknown", "status": v["status"]} for k in MAIN}
    return (oil(c, out) if any(v["due"] == "miles" for v in out.values()) else None), r


def schedule(c):
    rec = {"car": c, "looked_up": datetime.date.today().isoformat()}
    d = guide(c)
    if d: return {**rec, "source": "carmaker", "label": None if d["complete"] else MISSING, "guides": {str(c["year"]): d["guide"]["url"]}, "services": d["services"], "items": d["items"], "complete": d["complete"]}
    n, note = neighbors(c); rec.update(note)
    if n: return {**rec, "source": "neighbor_year", "label": f"Estimate, based on the {' and '.join(sorted(n['guides']))} guide{'s' if len(n['guides']) > 1 else ''}" + ("" if n["complete"] else ". " + MISSING), **n}
    s, raw = dealers(c); json.dump(raw, open(f"{common.WORK}/{B.slug(c)}-dealers.json", "w"), indent=1)
    lost = sum("reader failed" in (p.get("err") or "") for p in raw["pages"])
    if lost: rec["pages_unread"] = lost
    if s: return {**rec, "source": "dealers", "label": LABEL["dealers"], "services": s}
    return {**rec, "source": "none", "label": "We couldn't find a schedule", "services": {}}


def check(r):
    """No unlabeled mileage may leave this tool."""
    if r["source"] in ("neighbor_year", "dealers"):
        assert r["label"] and all(x["status"] != "from_guide" for x in r["services"].values())
    if r["source"] == "dealers": assert set(r["services"]) <= set(MAIN)
    if r["source"] == "none": assert not r["services"]
    its = r.get("items") or []
    assert not its or r["source"] in ("carmaker", "neighbor_year"), "only a carmaker's guide has a full list"
    for x in its:
        assert x["name"] and x["action"] in I.ACTIONS and x["quote"] and x["page"], "every item must point at its line in the guide"
        assert x["due"] == "oil_change" or (x["due"] == "miles") == bool(x.get("first_miles")), f"{x['name']}: a mileage without a source, or the other way around"
    if r["source"] == "carmaker": assert all(x["status"] in ("from_guide", "estimate") or (x["status"] == "typical" and (k == "engine_oil" or (k in HONDA_MILES and r["car"]["make"] in ("Honda", "Acura")))) for k, x in r["services"].items())
    assert all(x.get("basis") != "typical" or x["status"] != "from_guide" for x in r["services"].values()), "a typical mileage is never the guide's"
    if r["source"] != "none":          # with no schedule at all, the app adds the oil change itself
        o = r["services"].get("engine_oil")
        assert o is None if electric(r["car"]) else o and o["due"] == "miles" and o["every_miles"] in OIL_OK, "a car with an engine must have an oil change mileage"
    return r


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cars"); ap.add_argument("--cap", type=float, required=True); ap.add_argument("--out", required=True); a = ap.parse_args()
    common.WORK = os.path.abspath(a.out); common.LIBRARY = os.path.join(common.WORK, "library"); D = os.path.join(common.WORK, "schedules")
    os.makedirs(common.LIBRARY, exist_ok=True); os.makedirs(D, exist_ok=True)
    cars = json.load(open(a.cars)); start = common.spend(); common.cap[0] = start + a.cap
    unknown = sorted({c["make"] for c in cars} - set(common.DOM))
    if unknown: raise SystemExit(f"Add the official website for {', '.join(unknown)} to brands.json first.")
    def go(c):
        f = f"{D}/{B.slug(c)}.json"
        if os.path.exists(f): return
        t = datetime.datetime.now(); n = common.unanswered[0]
        try:
            r = check(schedule(c))
            if common.unanswered[0] != n: raise RuntimeError("the AI service stopped answering during this lookup, nothing saved")
        except Exception as e: return print(f"{B.slug(c):42} FAILED, run again: {e!r}"[:250], flush=True)
        r["seconds"] = round((datetime.datetime.now() - t).total_seconds()); json.dump(r, open(f, "w"), indent=1)
        print(f"{B.slug(c):42} {r['seconds']:4}s {r['source']:14} {sum(x['due'] == 'miles' for x in r['services'].values()):2} mileages  {r['label'] or ''}", flush=True)
    with cf.ThreadPoolExecutor(5) as ex: list(ex.map(go, cars))
    print(f"spent this run: ${common.spend() - start:.2f}")
