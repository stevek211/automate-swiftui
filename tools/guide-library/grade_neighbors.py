"""How often does the guide from one year later or earlier give the same schedule?"""
import json, os
from collections import Counter
import re
slug = lambda c, y: re.sub(r"[^a-z0-9]+", "-", f"{y} {c['make']} {c['model']} {re.search(r'[0-9.]+L', c['engine'])[0]}".lower())
def val(x):
    return ("mi", x["first_miles"], x.get("every_miles")) if x["due"] == "miles" else (x["due"],)
for d in (1, -1):
    t = Counter()
    for c in json.load(open("cars-fallback2.json")):
        true = json.load(open(f"work/finalB/library/{slug(c, c['year'])}.json"))["services"]; f = f"work/neighbors/library/{slug(c, c['year'] + d)}.json"
        n = json.load(open(f)) if os.path.exists(f) else {"status": "failed"}
        if n["status"] != "ok": print(c["year"], c["make"], c["model"], f"{d:+d}", n["status"]); t["cars without guide"] += 1; continue
        out = []
        for k, x in n["services"].items():
            a, b = val(x), val(true[k]); est = x["status"] == "estimate"
            if a[0] == "mi": t["miles shown"] += 1; t["miles " + ("same" if a == b else "different")] += 1
            if b[0] == "mi" and a[0] != "mi": t["miles lost"] += 1
            t["all same" if a == b else "all different"] += 1
            if a != b: out.append(f"{k}{' (est)' if est else ''}: neighbor {a} / this year {b}")
        print(c["year"], c["make"], c["model"], f"{d:+d}", "all same" if not out else out)
    print("==", f"{d:+d}", dict(t), "\n")
