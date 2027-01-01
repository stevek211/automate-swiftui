#!/usr/bin/env python3
"""Find and read official maintenance guides for a list of cars, and save one clean file per car.

  build_guides.py cars.json --cap 5        finish every car in the list, spending at most $5 in this run
  build_guides.py cars.json --cap 5 --redo ignore finished files and read again

cars.json: [{"year": 2025, "make": "Ford", "model": "F-150", "trim": "", "engine": "2.7L twin-turbo V6"}, ...]
"""
import argparse, concurrent.futures as cf, datetime, json, os, re, time
import common
from find_guide import find
import read_items as I
from read_guide import Doc, column_check, last_check, read, told


def slug(c):
    size = re.search(r"\d\.\d ?L", c.get("engine", ""))
    s = f"{c['year']} {c['make']} {c['model']} {c.get('trim', '')} {size.group(0) if size else ''}{' hybrid' if 'hybrid' in c.get('engine', '').lower() and 'mild' not in c.get('engine', '').lower() else ''}"
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def vehicle(c):
    s = f"{c['year']} {c['make']} {c['model']} {c.get('trim', '')}".strip()
    if c.get("engine"):
        s += f", {c['engine']}" + ("" if re.search("diesel|gasoline|^electric", c["engine"], re.I) else " (gasoline, not diesel)")
    return s + ", " + (c.get("drive") or "automatic if offered, drivetrain not stated")


def clean(k, x):
    """One service, in the shape the app would use."""
    v = x["final"]
    if v is None:
        return {"status": "unknown"}
    reads = x.get("second", []) + [x[r] for r in ("judge", "image", "text") if r in x]
    best = next((r["raw"] for r in reads if r["v"] == v), x["image"]["raw"])
    o = {"status": "estimate" if x["how"] == "estimate" else "from_guide"}
    if v[0] == "mi":
        limits = [r["raw"]["months"] for r in reads if r["raw"].get("months") and r["v"][0] == "mi" and r["v"][1] == v[1]]
        o.update(due="miles", first_miles=v[1], every_miles=v[2], every_months=max(sorted(set(limits)), key=limits.count) if limits else None)
        if x.get("one_time"):
            o.update(every_miles=None, one_time=True)
        if x.get("dashboard"):
            o["dashboard_reminder"] = True          # the car tells the driver; the mileage is the maximum
    elif v[0] == "mo":
        o.update(due="months", every_months=v[1])
        if x.get("repeat_months"):
            o.update(first_months=v[1], every_months=x["repeat_months"])
    elif v[0] == "monitor":
        limits = [x[r]["raw"].get("months") for r in ("judge", "image", "text") if r in x and x[r]["raw"].get("months")]
        o.update(due="dashboard_reminder", at_least_every_months=min(limits) if limits else None)
    else:
        return {**o, "due": "not_scheduled"}
    if x.get("equipment"):
        o["only_if_equipped"] = x["equipment"]
    return {**o, "only_for": best.get("applies_to"), "page": best.get("page"), "quote": best.get("quote")}


def add_items(c, log, rec):
    """For a car read before the full list existed: reads the other items from the same pages, without paying for the 14 services again."""
    g, r = log["guide"], log["reading"]; doc = Doc(g["sha"], vehicle(c)); doc.facts = (r.get("facts") or {}).get("agreed") or {}
    if say := told(doc.facts): doc.car += "; " + say
    for n, t in (r.get("pictures") or {}).items():          # pages whose text an AI had to read from the picture
        doc.plain[int(n) - 1] += "\n" + t; doc.lc[int(n)] = doc.plain[int(n) - 1]
    r["items"] = I.extract(doc, r["pages"]); finish(rec, r)


def finish(rec, reading):
    """Puts the items next to the 14 services, in the shape the app uses."""
    rec["items"], rec["services"] = I.public(reading["items"], rec["services"]); rec["format"] = I.FORMAT
    rec["complete"] = reading["items"]["complete"]


def one(c, redo):
    s, t = slug(c), time.time()
    out, raw = f"{common.LIBRARY}/{s}.json", f"{common.WORK}/{s}.json"
    log = json.load(open(raw)) if os.path.exists(raw) else {"car": c}
    if os.path.exists(out) and not redo and (rec := json.load(open(out)))["status"] == "ok":
        if rec.get("format", 1) >= I.FORMAT: return f"{s:44} already done"
        if log.get("reading") and any(os.path.exists(f"{common.FILES}/{log['guide']['sha']}{e}") for e in (".pdf", ".web.json")):
            add_items(c, log, rec); json.dump(log, open(raw, "w"), indent=1); json.dump(rec, open(out, "w"), indent=1)
            return f"{s:44} {time.time() - t:4.0f}s {len(rec['items'])} more items{'' if rec['complete'] else ', MAY BE INCOMPLETE'}"
        log = {"car": c}          # the download is gone: start over
    if not log.get("guide") or log["guide"]["kind"] == "html":
        log["search"] = find(c, log.get("search", {}).get("seen", []))
        log["guide"] = log["search"]["winner"]       # once chosen, the guide is kept
        json.dump(log, open(raw, "w"), indent=1)
    g = log["guide"]
    if not g or g["kind"] == "html":
        rec = {"car": c, "status": "no_guide", "guide": g and {"url": g["url"]}}
        msg = "NO GUIDE" + (" (part of a web page only)" if g else "")
    else:
        log["reading"] = read(Doc(g["sha"], vehicle(c)), I.extract)
        json.dump(log, open(raw, "w"), indent=1)
        sv = {k: clean(k, x) for k, x in log["reading"]["services"].items()}
        if g.get("summary"):          # only a help page that itself points to the real booklet: never presented as certain
            for x in sv.values():
                x["status"] = "estimate"
        rec = {"car": c, "status": "ok", "guide": {"url": g["url"], "pages": g["pages"], "file_date": g.get("edition", [""])[0][:8], "file_id": g["sha"], **({"page_urls": json.load(open(f"{common.FILES}/{g['sha']}.web.json"))["urls"]} if g["kind"] == "web" else {})}, "read_on": datetime.date.today().isoformat(), "services": sv}
        finish(rec, log["reading"])
        msg = f"ok, {len(rec['items'])} more items{'' if rec['complete'] else ' (MAY BE INCOMPLETE)'}, {sum(x['status'] == 'estimate' for x in sv.values())} estimates, {g['url'][-60:]}"
    json.dump(rec, open(out, "w"), indent=1)
    return f"{s:44} {time.time() - t:4.0f}s {msg}"


def recheck(c):
    """Only the column check and the check on limits, for a car that was read before that check existed."""
    s = slug(c); raw = f"{common.WORK}/{s}.json"; log = json.load(open(raw)); g, r = log["guide"], log["reading"]
    before = {k: x["final"] for k, x in r["services"].items()}
    for x in r["services"].values():
        for q in ("one_time", "equipment", "repeat_months"):
            x.pop(q, None)
    doc = Doc(g["sha"], vehicle(c)); column_check(doc, r["pages"], r["services"]); last_check(doc, r["pages"], r["services"])
    json.dump(log, open(raw, "w"), indent=1)
    rec = json.load(open(f"{common.LIBRARY}/{s}.json")); rec["services"] = {k: clean(k, x) for k, x in r["services"].items()}
    if r.get("items"): finish(rec, r)
    json.dump(rec, open(f"{common.LIBRARY}/{s}.json", "w"), indent=1)
    return f"{s:44} changed: " + (", ".join([f"{k} {before[k]} -> {x['final']} ({x['how']})" for k, x in r["services"].items() if x["final"] != before[k]] + [f"{k} one time" for k, x in r["services"].items() if x.get("one_time")] + [f"{k} then every {x['repeat_months']} months" for k, x in r["services"].items() if x.get("repeat_months")] + [f"{k} only with {x['equipment']}" for k, x in r["services"].items() if x.get("equipment")]) or "nothing")


def safe(c, redo, again=False):
    try:
        return recheck(c) if again else one(c, redo)
    except Exception as e:
        return f"{slug(c):44} FAILED {e!r}"[:260]          # nothing is saved, so running again retries it


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cars"); ap.add_argument("--cap", type=float, required=True); ap.add_argument("--redo", action="store_true"); ap.add_argument("--recheck", action="store_true")
    ap.add_argument("--out", help="save this run in its own folder, starting from nothing, to compare with another run")
    a = ap.parse_args()
    if a.out:
        common.WORK = os.path.abspath(a.out); common.LIBRARY = os.path.join(common.WORK, "library"); os.makedirs(common.LIBRARY, exist_ok=True)
    cars = json.load(open(a.cars)); start = common.spend(); common.cap[0] = start + a.cap
    unknown = sorted({c["make"] for c in cars} - set(common.DOM))
    if unknown:
        raise SystemExit(f"Add the official website for {', '.join(unknown)} to brands.json first.")
    with cf.ThreadPoolExecutor(8) as e:
        for f in cf.as_completed([e.submit(safe, c, a.redo, a.recheck) for c in cars]):
            print(f.result(), flush=True)
    print(f"spent this run: ${common.spend() - start:.2f}")
