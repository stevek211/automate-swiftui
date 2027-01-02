#!/usr/bin/env python3
"""Good schedules pass, and each kind of mistake is caught. No network, no cost. Run: python3 test_check_schedule.py"""
import copy, csv, glob, json, os, tempfile
import check_schedule as C

for f in sorted(glob.glob(f"{os.path.dirname(os.path.abspath(__file__))}/library/*.json")):       # verified cars of every kind
    d = json.load(open(f))
    if d["status"] == "ok": assert not C.wrong(d), (f, C.wrong(d))
charger = json.load(open(f"{os.path.dirname(os.path.abspath(__file__))}/../../evals/status-tests/charger-2019.json")); assert not C.wrong(charger), C.wrong(charger)

def broken(change):
    r = copy.deepcopy(charger); change(r); return C.wrong(r)
def service(k, **v): return lambda r: r["services"][k].update(v)
def expect(words, change): got = broken(change); assert len(got) == 1 and words in got[0], (words, got)

expect("engine oil: first at 50,000", service("engine_oil", first_miles=50000, every_miles=50000))
expect("spark plugs: every 1,000", service("spark_plugs", every_miles=1000))
expect("cabin filter: 240 months", service("cabin_filter", every_months=240))
expect("without a mileage", service("coolant", first_miles=None, every_miles=None))
expect("missing: spark plugs", lambda r: r["services"].pop("spark_plugs"))
expect("missing: engine air filter", service("engine_air_filter", due="unknown", first_miles=None, every_miles=None, every_months=None))
expect("guide's line says 150,000", service("coolant", quote="Flush and replace the engine coolant at 10 years or 150,000 miles"))
expect("listed twice: inspect CV Joint", lambda r: r["items"].append({**next(x for x in r["items"] if x["name"] == "CV joints"), "name": "CV Joint"}))
expect("inspect PCV valve: first at 900,000", lambda r: next(x for x in r["items"] if x["name"] == "PCV valve").update(first_miles=900000, every_miles=900000))
assert not broken(lambda r: r["items"].append({**r["items"][-1], "severe_only": True}))                 # severe driving is a separate list
assert not broken(service("differential_fluid", due="miles", first_miles=1200, every_miles=40000, quote=None))      # a break-in change

def electric(r):
    r["car"]["engine"] = "Electric"
    for k in C.ENGINE_ONLY: r["services"].pop(k)
assert not broken(electric)
def diesel(r): r["car"]["engine"] = "3.0L 6-cylinder diesel"; r["services"]["spark_plugs"] = {"due": "not_scheduled"}
assert not broken(diesel)
assert C.wrong({"source": "none", "services": {}}) == [] and C.estimate({"source": "dealers"}) and not C.estimate(charger)

with tempfile.TemporaryDirectory() as t:       # the same, from a database export
    with open(f"{t}/export.csv", "w", newline="") as f:
        w = csv.writer(f); w.writerow(["car_key", "source", "label", "format", "guides", "services", "items"])
        w.writerow(["2019-dodge-charger-5-7l", "carmaker", "", 2, "{}", json.dumps(charger["services"]), json.dumps(charger["items"])])
        w.writerow(["2020-x-y", "none", "", 2, "{}", "{}", "[]"])
    (k, r), (_, none) = C.read(f"{t}/export.csv"); assert k == "2019-dodge-charger-5-7l" and not C.wrong(r) and not C.wrong(none)
print("All passed")
