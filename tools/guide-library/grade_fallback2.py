"""Dealer fallback, seven main services only, against the hand-checked carmaker schedules.  grade_fallback2.py work/fb2A"""
import json, re, sys
from collections import Counter
D = sys.argv[1]; MAIN = "engine_oil tire_rotation cabin_filter engine_air_filter spark_plugs coolant brake_inspection".split(); t = {"main": Counter(), "other": Counter()}
for c in json.load(open("cars-fallback2.json")):
    s = re.sub(r"[^a-z0-9]+", "-", f"{c['year']} {c['make']} {c['model']} {re.search(r'[0-9.]+L', c['engine'])[0]}".lower())
    u, g = json.load(open(f"{D}/{s}.json"))["services"], json.load(open(f"work/finalB/library/{s}.json"))["services"]; print("\n" + s)
    for k, v in u.items():
        w = "main" if k in MAIN else "other"; x = g[k]; gm = (x["first_miles"], x.get("every_miles")) if x["due"] == "miles" else None
        if gm: t[w]["guide has miles"] += 1
        if v["status"] == "unofficial":
            m = (v["first_miles"], v["every_miles"]); r = "match" if m == gm else "WRONG" if gm else x["due"]; t[w][r] += 1; t[w]["shown"] += 1
            print(f"  {w:5} {k:20} {m} vs {gm or x['due']}  {r}", "" if r == "match" else f"{v.get('agree')}/{v.get('of')} {[q['url'].split('/')[2] for q in v['sources']]} dash={x.get('dashboard_reminder')} | {x.get('quote')}")
        elif w == "main": print(f"  main  {k:20} -- {v['status']} vs {gm or x['due']}")
for k, v in t.items(): print(k, dict(v))
