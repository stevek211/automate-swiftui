#!/usr/bin/env python3
"""Compare two runs: compare_runs.py library work/run2/library"""
import glob, json, os, sys
A, B = sys.argv[1:3]
key = lambda v: (v.get("due"), v.get("first_miles"), v.get("every_miles")) if v.get("due") == "miles" else (v.get("due"), v.get("every_months") if v.get("due") == "months" else None)
same = diff = 0; missing = []; guides = []; limits = []
for f in sorted(glob.glob(A + "/2025*.json")):
    s = os.path.basename(f)[5:-5]; a = json.load(open(f)); g = f"{B}/{os.path.basename(f)}"
    b = json.load(open(g)) if os.path.exists(g) else {"status": "not finished"}
    if a["status"] != "ok" or b["status"] != "ok":
        missing.append((s, b["status"], (b.get("guide") or {}).get("url"))); continue
    if a["guide"]["file_id"] != b["guide"]["file_id"]:
        guides.append((s, a["guide"]["url"], b["guide"]["url"]))
    for k, x in a["services"].items():
        y = b["services"][k]
        if key(x) == key(y):
            same += 1
            m = [v.get("every_months") or v.get("at_least_every_months") for v in (x, y)]
            if m[0] != m[1]: limits.append((s, k, *m))
        else:
            diff += 1; print("DIFF", s, k, key(x), x["status"], "->", key(y), y["status"], "| p", x.get("page"), y.get("page"))
print(f"same {same}, different {diff}"); print("missing:", *missing, sep="\n  "); print("different guide:", *guides, sep="\n  "); print("same mileage but different month limit:", len(limits), *limits, sep="\n  ")
