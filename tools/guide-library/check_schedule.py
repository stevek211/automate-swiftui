#!/usr/bin/env python3
"""Looks for schedules that came back but look wrong. Costs nothing: it only reads what was saved, and never changes it.

  check_schedule.py export.csv      checks saved schedules, exported from the database with
                                    select car_key, source, label, format, guides, services, items from public.car_schedules;
  check_schedule.py library/*.json  or finished lookups

It can't tell that a believable number is the wrong one. Only reading the guide can.
"""
import csv, json, re, sys

# The fewest and most miles that are believable for normal driving, and the most months. Wider than every schedule in library/.
MILES = {"engine_oil": (3000, 16000, 24), "tire_rotation": (3000, 16000, 24), "cabin_filter": (7500, 60000, 48), "engine_air_filter": (10000, 100000, 96),
         "spark_plugs": (20000, 150000, 180), "coolant": (20000, 240000, 240), "brake_fluid": (10000, 150000, 120), "transmission_fluid": (20000, 180000, 180),
         "transfer_case_fluid": (15000, 180000, 180), "differential_fluid": (15000, 180000, 180), "drive_belt": (5000, 180000, 180),
         "brake_inspection": (3000, 40000, 36), "fuel_filter": (10000, 180000, 180), "timing_belt": (50000, 180000, 180)}
ANY = (1000, 200000, 240)                       # the smaller items
BREAK_IN = 2000                                 # a first differential change at 1,200 miles is normal on some sports cars
NEEDED = ("engine_oil", "engine_air_filter", "brake_inspection", "spark_plugs")        # every gas car's guide has these
USUAL = ("tire_rotation", "cabin_filter", "coolant")                                   # BMW and MINI leave out two on purpose, nobody all three
ENGINE_ONLY = {"engine_oil", "engine_air_filter", "spark_plugs", "coolant"}
ESTIMATES = {"neighbor_year": "from the guides of the years around it", "dealers": "from dealer and repair sites, not the carmaker"}
IN_MILES = re.compile(r"(?i)(\d{1,3}(?:,\d{3})+|\d{4,6}) ?(?:mi\b|miles?\b)")

name = lambda k: k.replace("_", " ")
word = lambda s: re.sub(r"[^a-z]", "", (s or "").lower()).rstrip("s")


def timing(what, x, limits):
    low, high, months = limits; out = []; first, every = x.get("first_miles"), x.get("every_miles")
    if x.get("due") == "miles" and not first: out.append(f"{what}: due by miles, but without a mileage")
    for v, says in ((first, "first at"), (every, "every")):
        if not v or (says == "every" and v == first): continue
        if v > high or v < low and not (says == "first at" and v <= BREAK_IN and (every or 0) >= low): out.append(f"{what}: {says} {v:,} miles, expected {low:,} to {high:,}")
    for m in {x.get("every_months"), x.get("first_months")} - {None}:
        if m > months: out.append(f"{what}: {m} months, expected {months} at most")
    return out


def quoted(what, x):
    """The guide's own words name mileages, and the answer is none of them."""
    said = {int(n.replace(",", "")) for n in IN_MILES.findall(x.get("quote") or "")}; got = {x.get("first_miles"), x.get("every_miles")} - {None}
    if x.get("due") != "miles" or x.get("basis") or not said or not got or said & got: return []
    return [f"{what}: says {' then '.join(f'{n:,}' for n in sorted(got))} miles, but the guide's line says {', '.join(f'{n:,}' for n in sorted(said))}"]


def missing(r):
    services, engine = r.get("services") or {}, (r.get("car") or {}).get("engine") or ""
    electric = "engine_oil" not in services; diesel = re.search(r"(?i)diesel|tdi", engine)
    gone = lambda k: (services.get(k) or {}).get("due") in (None, "unknown", "not_scheduled") and not (electric and k in ENGINE_ONLY) and not (diesel and k == "spark_plugs")
    needed, usual = [k for k in NEEDED if gone(k)], [k for k in USUAL if gone(k)]
    lost = needed + (usual if needed or len(usual) == len(USUAL) else [])
    return [f"missing: {', '.join(name(k) for k in lost)}"] if lost else []


def twice(items):
    """The same work listed twice. Normal and severe driving are separate lists, and so are rows for different versions of the car."""
    seen, out = set(), []
    for x in items:
        k = (word(x.get("name")), x.get("action"), bool(x.get("severe_only")), x.get("only_for"))
        if k in seen: out.append(f"listed twice: {x.get('action')} {x.get('name')}")
        seen.add(k)
    return sorted(set(out))


def wrong(r):
    """Everything about a finished schedule that looks wrong, in plain words. Empty when it looks right."""
    if r.get("source") == "none": return []     # has its own alert
    out, items = missing(r), r.get("items") or []
    for k, x in (r.get("services") or {}).items(): out += timing(name(k), x, MILES.get(k, ANY)) + quoted(name(k), x)
    for x in items:
        what = f"{x.get('action')} {x.get('name')}"
        out += timing(what, x, ANY) + quoted(what, x)
    return out + twice(items)


def estimate(r): return ESTIMATES.get(r.get("source"))


def read(path):
    """(car, schedule) for each one in a database export or a finished lookup."""
    if path.endswith(".json"):
        d = json.load(open(path)); yield path.split("/")[-1][:-5], d; return
    csv.field_size_limit(10 ** 9)
    for row in csv.DictReader(open(path, newline="", encoding="utf-8-sig")):
        yield row["car_key"], {**row, "car": {"engine": row["car_key"].replace("-", " ")}, "services": json.loads(row["services"] or "{}"), "items": json.loads(row.get("items") or "[]")}


if __name__ == "__main__":
    if len(sys.argv) < 2: raise SystemExit(__doc__)
    cars = [(k, r) for p in sys.argv[1:] for k, r in read(p) if r.get("status", "ok") == "ok"]; bad = 0
    for k, r in cars:
        found = wrong(r); bad += bool(found)
        if found or estimate(r) or r.get("source") == "none": print(k, *(["no schedule found"] if r.get("source") == "none" else []), *([f"estimate, {estimate(r)}"] if estimate(r) else []), *found, sep="\n    ")
    print(f"\n{len(cars)} schedules checked, {bad} look wrong, {sum(bool(estimate(r)) for _, r in cars)} are estimates")
