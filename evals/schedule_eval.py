#!/usr/bin/env python3
"""Repeatability and accuracy eval for the Perplexity maintenance-schedule lookup.

  run    look each car up several times with the app's real lookup code, then score
  score  re-score an existing results folder

Repeatability: for each car, do the runs agree with each other on every service?
Accuracy:      for cars with a hand-checked file in golden/, do the runs match it?

Each lookup makes up to ~7 Perplexity calls (roughly $0.25) and takes a few minutes.
"""
import argparse
import collections
import concurrent.futures
import datetime
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
APP = os.path.join(REPO, "claude automate")
BINARY = os.path.join(HERE, ".build", "schedule-eval")
# The app's real sources, compiled as-is. Only analytics and notifications are stubbed.
SOURCES = [
    os.path.join(HERE, "runner", "main.swift"),
    os.path.join(HERE, "runner", "Stubs.swift"),
    os.path.join(HERE, "runner", "OldAISearch.swift"),
    os.path.join(APP, "Services", "MaintenanceScheduleMath.swift"),
    os.path.join(APP, "Services", "ServicePlanBuilder.swift"),
    os.path.join(APP, "Services", "SupabaseConfig.swift"),
    os.path.join(APP, "Services", "ToyotaScheduleService.swift"),
    os.path.join(APP, "Models", "ServicePlan.swift"),
    os.path.join(APP, "Models", "Vehicle.swift"),
    os.path.join(APP, "Models", "MaintenanceItem.swift"),
]

# Services every schedule should agree on. First matching rule wins, so the specific
# fluids come before the generic "oil" rules.
CORE_RULES = [
    ("timing_belt", lambda n, a: "timing belt" in n),
    ("drive_belt", lambda n, a: "drive belt" in n or "serpentine" in n or "accessory belt" in n),
    ("spark_plugs", lambda n, a: "spark plug" in n),
    ("cabin_filter", lambda n, a: any(w in n for w in ("cabin", "pollen", "microfilter", "climate control air"))),
    ("fuel_filter", lambda n, a: "fuel filter" in n),
    ("engine_air_filter", lambda n, a: "air cleaner" in n or "air filter" in n),
    ("brake_fluid", lambda n, a: "brake fluid" in n),
    ("coolant", lambda n, a: "coolant" in n),
    ("transfer_case_fluid", lambda n, a: "transfer" in n),
    ("differential_fluid", lambda n, a: "differential" in n),
    ("transmission_fluid", lambda n, a: any(w in n for w in ("transmission", "transaxle", "atf", "cvt fluid"))),
    ("oil_filter", lambda n, a: "oil filter" in n),
    ("engine_oil", lambda n, a: any(w in n for w in ("engine oil", "motor oil", "oil change", "oil & filter", "oil and filter")) or n == "oil"),
    ("tire_rotation", lambda n, a: ("tire" in n or "tyre" in n) and ("rotat" in n or a == "rotate" or n.startswith("tires"))),
    ("brake_pads", lambda n, a: "brake" in n and any(w in n for w in ("pad", "lining", "disc", "rotor")) or n == "brakes"),
    ("valve_clearance", lambda n, a: "valve clearance" in n),
]
CORE_KEYS = [key for key, _ in CORE_RULES]


def slug(car):
    text = " ".join(str(car.get(k) or "") for k in ("year", "make", "model", "trim"))
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def service_key(item):
    name = re.sub(r"\([^)]*\)", " ", item["name"].lower())
    name = re.sub(r"\s+", " ", name).strip()
    for key, rule in CORE_RULES:
        if rule(name, item["action"]):
            return key
    return "other:" + re.sub(r"[^a-z0-9]+", " ", name).strip()


def value_of(item):
    """What the user sees on the timeline for this item."""
    if item["type"] == "one_time":
        return ("once", item.get("resolvedFirstDueMiles"), None, item["severeOnly"])
    return ("every", item.get("resolvedFirstDueMiles"), item.get("resolvedIntervalMiles"), item["severeOnly"])


def describe(value, estimated=False):
    if value is None:
        return "missing"
    kind, first, interval, severe = value
    miles = lambda m: "?" if m is None else f"{m:,}"
    if kind == "once":
        text = f"once at {miles(first)}"
    elif first == interval:
        text = f"every {miles(interval)}"
    else:
        text = f"first {miles(first)}, then every {miles(interval)}"
    return text + (" (severe only)" if severe else "") + (" [app estimate]" if estimated else "")


def summarize_run(run):
    """service key -> (value, estimated); plus how many extra items shared a key."""
    services, duplicates = {}, 0
    # When a service is listed twice, the normal-duty repeating row is the one compared
    # (not a severe-only row or a one-off such as a break-in oil change).
    for item in sorted(run["items"], key=lambda i: (i["severeOnly"], i["type"] == "one_time")):
        key = service_key(item)
        if key in services:
            duplicates += 1
            continue
        services[key] = (value_of(item), item["usesTypicalInterval"])
    return services, duplicates


# ---------------------------------------------------------------- run

def build():
    missing = [s for s in SOURCES if not os.path.exists(s)]
    if missing:
        sys.exit("Missing source files:\n  " + "\n  ".join(missing))
    os.makedirs(os.path.dirname(BINARY), exist_ok=True)
    if os.path.exists(BINARY) and all(os.path.getmtime(s) < os.path.getmtime(BINARY) for s in SOURCES):
        return
    print("Building runner from the app's sources…")
    result = subprocess.run(
        ["swiftc", "-O", "-enable-bare-slash-regex", "-o", BINARY] + SOURCES,
        capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(result.stderr[-4000:])


def perplexity_key():
    settings = os.path.join(REPO, "tools", "guide-library", "service.env")
    return os.environ.get("PERPLEXITY_API_KEY") or re.search(r"^PERPLEXITY_API_KEY=(\S+)", open(settings).read(), re.M).group(1)


def run_car(car, runs, out):
    car_dir = os.path.join(out, slug(car))
    home = os.path.join(car_dir, ".home")
    os.makedirs(os.path.join(home, "Documents"), exist_ok=True)
    env = dict(os.environ, CFFIXED_USER_HOME=home, PERPLEXITY_API_KEY=perplexity_key())
    with open(os.path.join(car_dir, "log.txt"), "w") as log:
        code = subprocess.run([BINARY, json.dumps(car), str(runs), car_dir],
                              env=env, stdout=log, stderr=subprocess.STDOUT).returncode
    return slug(car), code


def cmd_run(args):
    with open(args.cars) as f:
        cars = json.load(f)
    if args.only:
        cars = [c for c in cars if any(o.lower() in slug(c) for o in args.only)]
    if not cars:
        sys.exit("No cars match.")
    lookups = len(cars) * args.runs
    print(f"{len(cars)} cars x {args.runs} runs = {lookups} lookups "
          f"(roughly ${lookups * 0.25:.2f} of Perplexity usage, a few minutes each).")
    if not args.yes and input("Continue? [y/N] ").strip().lower() != "y":
        sys.exit(0)
    build()
    out = args.out or os.path.join(HERE, "results", datetime.datetime.now().strftime("%Y%m%d-%H%M%S"))
    os.makedirs(out, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for name, code in pool.map(lambda c: run_car(c, args.runs, out), cars):
            print(f"  finished {name}" + ("" if code == 0 else f" (runner exit {code} — see log.txt)"))
    score(out, args.golden)


# ---------------------------------------------------------------- score

def load_runs(car_dir):
    runs = []
    for name in sorted(os.listdir(car_dir)):
        if re.fullmatch(r"run-\d+\.json", name):
            with open(os.path.join(car_dir, name)) as f:
                runs.append(json.load(f))
    return runs


def score_golden(golden, summaries):
    """Returns (correct, total, list of wrong-answer lines)."""
    correct = total = 0
    wrong = []
    for key, want in golden.get("services", {}).items():
        for index, (services, _) in enumerate(summaries, 1):
            total += 1
            got = services.get(key)
            if want.get("absent"):
                ok = got is None
                expected = "not on the schedule"
            elif got is None:
                ok, expected = False, json.dumps(want)
            else:
                (kind, first, interval, severe), estimated = got
                expected = json.dumps(want)
                if want.get("condition_based"):
                    ok = estimated
                else:
                    ok = not estimated
                    if "one_time" in want:
                        ok &= (kind == "once") == want["one_time"]
                    if "interval_miles" in want:
                        ok &= interval == want["interval_miles"]
                    if "first_due_miles" in want:
                        ok &= first == want["first_due_miles"]
                    if "severe_only" in want:
                        ok &= severe == want["severe_only"]
            if ok:
                correct += 1
            else:
                shown = describe(got[0], got[1]) if got else "missing"
                wrong.append(f"  - {key}, run {index}: got {shown}; expected {expected}")
    return correct, total, wrong


def score(out, golden_dir):
    lines = [f"# Schedule lookup eval — {os.path.basename(out)}", ""]
    table = []
    details = []
    for name in sorted(os.listdir(out)):
        car_dir = os.path.join(out, name)
        if not os.path.isdir(car_dir):
            continue
        runs = load_runs(car_dir)
        good = [r for r in runs if not r.get("error") and r["items"]]
        if not runs:
            continue
        summaries = [summarize_run(r) for r in good]

        # Repeatability on the core services.
        keys = sorted({k for services, _ in summaries for k in services})
        core = [k for k in CORE_KEYS if k in keys]
        agreement, disagreements = [], []
        for key in core:
            values = [services.get(key, (None, False)) for services, _ in summaries]
            counts = collections.Counter(v[0] for v in values)
            share = counts.most_common(1)[0][1] / len(values)
            agreement.append(share)
            if share < 1:
                shown = " | ".join(describe(v[0], v[1]) for v in values)
                disagreements.append(f"  - {key}: {shown}")
        repeat = sum(agreement) / len(agreement) if agreement else None

        # Other (non-core) items that only some runs returned.
        others = [k for k in keys if k.startswith("other:")]
        unstable = [k[6:] for k in others if sum(k in s for s, _ in summaries) < len(summaries)]

        items = [i for r in good for i in r["items"]]
        estimated = sum(i["usesTypicalInterval"] for i in items) / len(items) if items else 0
        duplicates = sum(d for _, d in summaries)
        counts = "/".join(str(len(r["items"])) for r in good) or "-"

        accuracy = "-"
        wrong = []
        golden_path = os.path.join(golden_dir, name + ".json")
        if os.path.exists(golden_path) and summaries:
            with open(golden_path) as f:
                correct, total, wrong = score_golden(json.load(f), summaries)
            accuracy = f"{correct}/{total} ({correct / total:.0%})" if total else "-"

        table.append((name, f"{len(good)}/{len(runs)}",
                      "-" if repeat is None or len(good) < 2 else f"{repeat:.0%}",
                      accuracy, counts, f"{estimated:.0%}", str(duplicates)))

        section = [f"## {name}", ""]
        for r in runs:
            if r.get("error"):
                section.append(f"- Run {r['run']} failed: {r['error']}")
        if disagreements:
            section += ["Core services the runs disagree on (one value per run):"] + disagreements
        elif len(good) > 1:
            section.append("All core services agree across runs.")
        if unstable:
            section.append(f"Other items only some runs returned ({len(unstable)}): " + ", ".join(unstable))
        if wrong:
            section += ["Wrong against the hand-checked schedule:"] + wrong
        details += section + [""]

    headers = ("Car", "Runs OK", "Repeatability", "Accuracy", "Items per run", "App-estimated", "Duplicates")
    widths = [max(len(h), *(len(row[i]) for row in table)) for i, h in enumerate(headers)] if table else []
    fmt = lambda row: "| " + " | ".join(c.ljust(w) for c, w in zip(row, widths)) + " |"
    if table:
        lines += [fmt(headers), "|" + "|".join("-" * (w + 2) for w in widths) + "|"] + [fmt(r) for r in table]
    lines += [
        "",
        "- Repeatability: share of runs that give the most common answer, averaged over the core services "
        "(100% = every run identical on every core service).",
        "- Accuracy: core services matching the hand-checked file in golden/, over all runs. '-' = no file yet.",
        "- App-estimated: share of items where the lookup gave no interval and the app filled in a typical one.",
        "- Duplicates: items that repeat a service already in the same run.",
        "",
    ] + details
    report = "\n".join(lines)
    with open(os.path.join(out, "report.md"), "w") as f:
        f.write(report)
    print("\n" + report)
    print(f"Report saved to {os.path.join(out, 'report.md')}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    run = sub.add_parser("run", help="look cars up and score the results")
    run.add_argument("--cars", default=os.path.join(HERE, "cars.json"))
    run.add_argument("--only", nargs="*", help="only cars whose name contains one of these (e.g. bmw civic)")
    run.add_argument("--runs", type=int, default=3, help="lookups per car (default 3)")
    run.add_argument("--jobs", type=int, default=1, help="cars looked up at once (default 1; more hits Perplexity rate limits)")
    run.add_argument("--out", help="results folder (default evals/results/<timestamp>)")
    run.add_argument("--golden", default=os.path.join(HERE, "golden"))
    run.add_argument("--yes", action="store_true", help="skip the cost confirmation")
    run.set_defaults(func=cmd_run)
    sc = sub.add_parser("score", help="re-score an existing results folder")
    sc.add_argument("results")
    sc.add_argument("--golden", default=os.path.join(HERE, "golden"))
    sc.set_defaults(func=lambda a: score(os.path.abspath(a.results), a.golden))
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
