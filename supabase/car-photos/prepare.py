#!/usr/bin/env python3
"""Turns folders of car photos into what the car-image function reads.

    python3 supabase/car-photos/prepare.py ~/Downloads supabase/migrations/<time>_car_photos.sql

cars.json says which car each pair of photos shows. The photographer and license come from the SOURCE-CREDITS.csv in each
folder, and a photo without a credit is refused. Writes the copies to upload to supabase/car-photos/files (not in git), and
the rows that describe them to the migration. The originals are only read.
"""
import csv, json, pathlib, subprocess, sys

here = pathlib.Path(__file__).parent
photos, migration = pathlib.Path(sys.argv[1]).expanduser(), pathlib.Path(sys.argv[2])
cars = json.loads((here / "cars.json").read_text())
out = here / "files"
out.mkdir(exist_ok=True)

credits = {}
for folder in {pathlib.PurePath(p).parts[0] for c in cars for p in c["photos"]}:
    with open(photos / folder / "SOURCE-CREDITS.csv", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            credits[f"{folder}/{row['filename']}"] = row

def sql(v):
    if v is None: return "null"
    if isinstance(v, bool): return str(v).lower()
    if isinstance(v, int): return str(v)
    if isinstance(v, list): return "array[" + ", ".join(map(sql, v)) + "]::text[]"
    return "'" + str(v).replace("'", "''") + "'"

boxes, sets, rows = [], [], []
for c in cars:
    if not c["from"] <= c["year"] <= c["to"]: sys.exit(f"{c['id']}: {c['year']} is outside {c['from']}-{c['to']}")
    licenses = {credits[p]["license"] for p in c["photos"]}
    if len(licenses) != 1: sys.exit(f"{c['id']}: photos under different licenses: {licenses}")
    sets.append("(" + ", ".join(map(sql, [c["id"], c["make"], c["models"], c["trims"], c["body"], c.get("cab", ""), c["from"], c["to"],
                                          c.get("only_this_trim", False), c.get("extras", ""), licenses.pop()])) + ")")
    for n, p in enumerate(c["photos"], 1):
        r = credits[p]
        name = f"{c['id']}/{n}.jpg"
        (out / c["id"]).mkdir(exist_ok=True)
        boxes.append({"from": str(photos / p), "to": str(out / name), "boxes": c.get("hide", {}).get(str(n), [])})
        rows.append("(" + ", ".join(map(sql, [name, c["id"], n, r["photographer"], r["license"], r["license_url"], r["original_source"], r["changes"]])) + ")")

subprocess.run(["swift", str(here / "copy.swift")], input=json.dumps(boxes).encode(), check=True)
migration.write_text(f"""-- Written by supabase/car-photos/prepare.py from cars.json. The photos themselves go in the private car-references bucket.
insert into public.car_reference_sets (id, make, models, trims, body_style, cab, year_from, year_to, only_this_trim, extras, license) values
{(","+chr(10)).join(sets)}
on conflict (id) do nothing;

insert into public.car_reference_photos (path, set_id, position, photographer, license, license_url, source_url, changes) values
{(","+chr(10)).join(rows)}
on conflict (path) do nothing;
""")
print(f"{len(sets)} cars, {len(rows)} photos, {sum(f.stat().st_size for f in out.rglob('*.jpg')) / 1e6:.0f} MB")
