"""Checks the rules in read_items.py that code enforces, with made-up AI answers. No network, no cost.
Run: python3 test_read_items.py"""
import json, re
import read_guide as R, read_items as I

fails = 0
def ok(what, good):
    global fails
    fails += not good; print("ok  " if good else "FAIL", what)


PAGE = """Every 10,000 miles
Replace the widget filter
Inspect battery and clean and tighten terminals as required
Every 20,000 miles
Adjust parking brake on vehicles equipped with four wheel disc brakes
Replace the transfer case fluid, all wheel drive only
Once a month check tire pressure
Inspect front suspension, tie rod ends, boot seals, and replace if necessary
Inspect the wiring harness for damage"""


class Doc:
    web = True; car = "2019 Test Car"; plain = [PAGE]
    def __init__(s, drive=("2wd", "awd")): s.facts = {"drive": list(drive)}
    def label(s, n): return f"[PDF page {n}]"
    def layout(s, n): return s.plain[n - 1]
    def image(s, n): return I.text(s.plain[n - 1])


def row(name, action, quote, miles=None, **k):
    return {"name": name, "action": action, "quote": quote, "page": 1, "due": "miles" if miles else "unknown", "first_miles": miles, "every_miles": miles, **k}


FILTER = row("Widget filter", "replace", "Replace the widget filter", 10000)
BATTERY = row("Battery", "inspect", "Inspect battery and clean and tighten terminals as required", 10000, if_needed="Clean and tighten terminals as required")
PARKING = row("Parking brake", "adjust", "Adjust parking brake on vehicles equipped with four wheel disc brakes", 20000, only_for="vehicles equipped with four wheel disc brakes")
TRANSFER = row("Transfer case fluid", "replace", "Replace the transfer case fluid, all wheel drive only", 20000, only_for="all wheel drive only", service="transfer_case_fluid")
TIRES = row("Tire pressure", "inspect", "Once a month check tire pressure", due="months", months=1)
HARNESS = row("Wiring harness", "inspect", "Inspect the wiring harness for damage", 20000)
SHARED = "Inspect front suspension, tie rod ends, boot seals, and replace if necessary"
SUSPENSION, RODS = row("Front suspension", "inspect", SHARED, 20000), row("Tie rods and boot seals", "inspect", SHARED)
ALL = [FILTER, BATTERY, PARKING, TRANSFER, TIRES, SUSPENSION]


def run(a=ALL, b=ALL, drive=("2wd", "awd"), answers=None, lines="missed", forget=0, third=20000, other=()):
    """The whole reading with stand-ins. `forget`: how many times the merge loses its first row. `answers`: what the AIs say about each condition."""
    state = {"forget": forget, "merges": 0}
    def ask(model, content, maxout=9000):
        t = content[0]["text"]
        if "Two readers each listed" in t:
            state["merges"] += 1; rows = [json.loads(l) for l in t.split("Rows:\n")[1].split("\n\n<document>")[0].split("\n")]
            if state["forget"] > 0: state["forget"] -= 1; rows = rows[1:]
            by = {}
            for r in rows: by.setdefault((r["name"], r["action"]), {**r, "from": []})["from"].append(r["id"])
            return {"items": list(by.values()), "left_out": []}
        if "These lines of the document" in t:
            ids = re.findall(r"(?m)^(L\d+) \(page", t); return {"lines": {i: lines for i in ids}, "items": [HARNESS] if lines == "missed" else []} if lines else {}
        if "Below are rows of a maintenance guide" in t: return {"other": [f"R{n}" for n in other if model == I.TXT or len(other) > 1]}
        if "give the miles at which" in t: return {q: {"first_miles": third, "every_miles": third, "milestones": []} for q in re.findall(r"(?m)^(Q\d+):", t)}
        return {"items": a if model == I.IMG else b}
    def known(model, content, system, maxout):
        assert system == I.KNOW
        cs = dict(re.findall(r"(?m)^(C\d+): condition: (.*?) \|", content[0]["text"])); out = {}
        for c, cond in cs.items():
            said = next((v for k, v in (answers or {}).items() if k in cond), "some")
            out[c] = {"answer": said if isinstance(said, str) else said[(I.IMG, I.TXT, I.JUDGE).index(model)]}
        return out
    I.ask, R._ask = ask, lambda m, c, system, maxout=9000: known(m, c if isinstance(c, list) else [I.text(c)], system, maxout)
    got = I.read_items(Doc(drive), [1]); got["by"] = {x["name"]: x for x in got["items"]}; got["merges"] = state["merges"]
    return got


# Nothing disappears without a reason
r = run()
ok("every row both readers found is kept", {x["name"] for x in ALL} <= set(r["by"]))
ok("a line nobody quoted is asked about and added", "Wiring harness" in r["by"])
ok("a complete reading says so", r["complete"])
ok("a row only one reader found is kept too", "Battery" in run(b=[FILTER, PARKING, TRANSFER, TIRES])["by"])
r = run(forget=1); ok("a row the merge lost is asked about again", r["merges"] == 2 and "Widget filter" in r["by"] and r["complete"])
r = run(a=ALL, b=[BATTERY], forget=9); ok("a row that stays lost makes the reading incomplete", r["unaccounted"] and not r["complete"])
ok("a line without an answer makes it incomplete", not run(lines=None)["complete"])
ok("'covered' lines are fine", run(lines="covered")["complete"])
r = run(a=ALL + [row("Flux capacitor", "replace", "Renew flux capacitor yearly", 10000)]); ok("wording that isn't in the guide is left out, and said", "Flux capacitor" not in r["by"] and not r["complete"])
try: run(b=[]); ok("an empty reading is refused", False)
except RuntimeError: ok("an empty reading is refused", True)

# Nothing is made up
r = run(a=[{**FILTER, "first_miles": 45000, "every_miles": 45000}], b=[{**FILTER, "first_miles": 45000, "every_miles": 45000}])
ok("a mileage that isn't on the page is dropped, the item stays", r["by"]["Widget filter"]["due"] == "unknown" and r["by"]["Widget filter"]["first_miles"] is None)
ok("one reader's mileage needs a third look: agreed", run(b=[FILTER, BATTERY, TRANSFER, TIRES, SUSPENSION])["by"]["Parking brake"]["first_miles"] == 20000)
ok("one reader's mileage needs a third look: not agreed", run(b=[FILTER, BATTERY, TRANSFER, TIRES, SUSPENSION], third=10000)["by"]["Parking brake"]["due"] == "unknown")
cut = {**RODS, "quote": SHARED[:50]}
ok("two parts in one guide row share its mileage", run(a=ALL + [RODS], b=ALL + [RODS])["by"]["Tie rods and boot seals"]["first_miles"] == 20000)
ok("also when one quote was cut short", run(a=ALL + [cut], b=ALL + [cut])["by"]["Tie rods and boot seals"]["first_miles"] == 20000)
ok("a short row isn't another row that starts the same", not I.one_row("Inspect front suspension", "Inspect front suspension ball joints and bushings"))
ok("time-only work keeps its time", (r := run()["by"]["Tire pressure"])["due"] == "months" and r["months"] == 1)
mk = lambda id, name, due, quote, **k: {**{"id": id, "name": name, "action": "inspect", "due": due, "severe_only": False, "only_for": None, "page": 1, "quote": quote, "first_miles": None, "every_miles": None, "milestones": [], "months": None, "oil_changes": None}, **k}
month = mk("a1", "Battery", "months", "Once a month inspect the battery", months=1); oilrow = mk("a2", "Battery", "oil_change", "Inspect battery at every oil change", oil_changes=1); lamp = mk("b3", "Exterior lamps", "oil_change", "Exterior lamps operation", oil_changes=1)
v = I.by_visit([{**month, "from": ["a1", "a2"]}], [month, oilrow]); ok("a monthly check also due at the oil change keeps the visit", len(v) == 1 and v[0]["due"] == "oil_change" and v[0]["quote"] == oilrow["quote"] and v[0]["months"] == 1)
v = I.by_visit([{**month, "from": ["a1", "b3"]}], [month, lamp]); ok("under another name it gets its own row", [x["due"] for x in v] == ["months", "oil_change"] and v[1]["name"] == "Exterior lamps")
v = I.by_visit([{**month, "from": ["a1", "a2"]}], [month, {**oilrow, "severe_only": True}]); ok("a severe-only visit isn't taken for normal driving", len(v) == 1 and v[0]["due"] == "months")
ok("a check that is only monthly stays monthly", I.by_visit([{**month, "from": ["a1"]}], [month])[0]["due"] == "months")
ok("'as required' stays with the check", run()["by"]["Battery"]["action"] == "inspect" and run()["by"]["Battery"]["if_needed"])

# Conditions
ok("four wheel disc brakes isn't four-wheel drive", "Parking brake" in run(drive=["2wd"])["by"])
ok("a 2WD car has no transfer case", "Transfer case fluid" not in run(drive=["2wd"])["by"])
ok("leaving out another car's row isn't incomplete", run(drive=["2wd"])["complete"])
p = run(answers={"four wheel disc": "always"})["by"]["Parking brake"]; ok("a condition all three say is met is dropped", p["only_for"] is None and p["condition_met"])
ok("one all three say is never met leaves the row out", "Transfer case fluid" not in run(answers={"all wheel drive": "never"})["by"])
p = run(answers={"four wheel disc": ("always", "always", "some")})["by"]["Parking brake"]; ok("two of three settles nothing", p["only_for"] is not None)
ok("a row both call another model's is left out", "Widget filter" not in run(other=(0, 9))["by"])
ok("one of two isn't enough", "Widget filter" in run(other=(0,))["by"])

# What the app gets
pub = lambda its, services=None: I.public({"items": [I.tidy(x) for x in its]}, services or {})[0]
oil = {"engine_oil": {"due": "miles", "first_miles": 10000, "every_miles": 10000}}
ok("a main service isn't listed twice", not pub([row("Engine oil and filter", "replace", "Replace the engine oil", 10000, service="engine_oil")], oil))
ok("its severe timing is kept apart", pub([row("Engine oil", "replace", "Replace the engine oil", 4000, service="engine_oil", severe_only=True)], oil)[0]["severe_only"])
ok("a main service without an answer keeps the item", len(pub([row("Engine oil", "replace", "Replace the engine oil", 10000)], {"engine_oil": {"due": "unknown"}})) == 1)
legend = "Adjust or replace if necessary"
ok("a legend repeated on every row is dropped", not any("if_needed" in x for x in pub([row(f"Part {n}", "inspect", "Inspect", 10000, if_needed=legend) for n in range(5)])))
ok("one row's own follow-up is kept", pub([BATTERY])[0]["if_needed"])
each = [{"name": "Hoses", "action": "inspect", "due": "oil_change", "oil_changes": 2}]
ok("every second oil change gets its mileage", I.with_oil(each, oil)[0]["first_miles"] == 20000)
ok("no oil mileage, none made up", "first_miles" not in I.with_oil(each, {"engine_oil": {"due": "dashboard_reminder"}})[0])

# The most miles a guide allows
top = lambda t: R.MAX.findall(t)
ok("'should not exceed' is a maximum", top("Oil change intervals should not exceed 10,000 miles") == ["10,000"])
ok("so is 'under no circumstances'", top("NOTE: Under no circumstances should oil change intervals exceed 10,000 miles (16,000 km), 12 months") == ["10,000"])
ok("'if you exceed' isn't", not top("If trips exceed 10,000 miles a year, no circumstances change"))

# A guide from the years around this one
a = pub([FILTER, BATTERY]); b = pub([FILTER, {**BATTERY, "first_miles": 20000, "every_miles": 20000}]); m = {x["name"]: x for x in I.agree([a, b])}
ok("years that agree keep the mileage", m["Widget filter"]["first_miles"] == 10000)
ok("years that differ keep the item without one", m["Battery"]["due"] == "unknown" and "first_miles" not in m["Battery"] and len(m) == 2)

print("\nAll passed" if not fails else f"\n{fails} failed"); raise SystemExit(bool(fails))
