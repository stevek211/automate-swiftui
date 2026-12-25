"""Compares unofficial answers with the carmaker schedules already checked by hand.  grade_unofficial.py work/unofficialA"""
import json, os, sys
from collections import Counter
D = sys.argv[1]; T = "work/finalB/library"; c = {"unofficial": Counter(), "no_trusted_source": Counter()}
for car in json.load(open("cars-unofficial.json"))[6:]:
    import re
    s = re.sub(r"[^a-z0-9]+", "-", f"{car['year']} {car['make']} {car['model']} {re.search(r'[0-9.]+L', car['engine'])[0]}".lower())
    u, t = json.load(open(f"{D}/{s}.json"))["services"], json.load(open(f"{T}/{s}.json"))["services"]
    print("\n" + s)
    for k, v in u.items():
        g = t[k]; gm = (g.get("first_miles"), g.get("every_miles")) if g["due"] == "miles" else None
        if v["status"] in c:
            m = (v["first_miles"], v["every_miles"]); r = "match" if m == gm else "WRONG MILES" if gm else "guide: " + g["due"]
            c[v["status"]][r] += 1; print(f"  {k:20} {v['status'][:10]:10} {m} vs {gm or g['due']}  {r}  {v['tally']}")
        elif gm: c.setdefault("no answer where guide has miles", Counter())[v["status"]] += 1
for k, v in c.items(): print(k, dict(v))
