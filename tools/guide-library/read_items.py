"""Reads EVERY maintenance action in a guide, not only the 14 main services.

Two AIs list all rows on their own. A third merges the lists, and must account for every row: kept, or left out with a reason.
Then code looks for schedule lines nobody quoted and asks about those, so nothing is dropped without anyone noticing.
A mileage is kept only when code can find it on the page; otherwise the item stays, marked "unknown". Nothing is ever invented."""
import collections, concurrent.futures as cf, difflib, re
import columns
import read_guide as R
from read_guide import IMG, TXT, JUDGE, PDFL, S14, ROWS, ask, text, proof, sq
import pypdfium2 as pdfium

FORMAT = 2
ACTIONS = ("replace", "inspect", "rotate", "adjust", "clean", "lubricate", "tighten", "top_up", "test", "perform")
LOOK = ("inspect", "test")
DUE = ("miles", "months", "oil_change", "dashboard", "unknown")
SHAPE = """{"name":"short plain part name, 1 to 5 words, sentence case, no verb, no conditions","action":"%s","due":"miles|months|oil_change|dashboard|unknown","first_miles":int|null,"every_miles":int|null,"milestones":[int],"months":int|null,"first_months":int|null,"oil_changes":int|null,"severe_only":bool,"only_for":"words from the document"|null,"when":"the document's own words for when, if no mileage, months or oil change says it"|null,"if_needed":"follow-up work the document asks for only if the check calls for it"|null,"service":"key"|null,"page":int,"quote":"exact words copied from the document"}""" % "|".join(ACTIONS)
RULES = """List EVERY maintenance action this document schedules for the vehicle below: replacing, inspecting, checking, rotating, adjusting, cleaning, lubricating, tightening, topping up, testing. Small ones too. This is a complete list, not a summary.
Each item: """ + SHAPE + """
Rules:
- One item per part and action. "Inspect front suspension, tie rod ends, boot seals" is separate items for parts that are separate assemblies ("Front suspension", "Tie rods & boot seals"). "Rotate tires" and "Inspect tires" are two items. Keep the parts of one assembly together ("Brake pads, shoes and rotors" are "Brakes").
- Work asked for only if the check calls for it is not an item of its own: "Inspect battery and clean and tighten terminals as required" is one "inspect" item "Battery" with if_needed "Clean and tighten terminals as required". "Inspect, and replace if necessary" is "inspect" with if_needed "Replace if necessary". "Clean and tighten terminals" with no such condition is two items.
- "check", "look at", "visually inspect" are "inspect". "change", "renew", "flush" are "replace". "add" or "fill" to the mark is "top_up". Keep the document's own action, never upgrade an inspection to a replacement.
- due "miles": a mileage is given. first_miles is the first time, every_miles the repeat. For a table or a mileage checklist, find EVERY column or page where it is marked and list all those mileages in "milestones". Columns may be in thousands, and rows of kilometers or months sit next to miles. Marked once: use that mileage for both.
- due "oil_change": done at every oil change or service visit, with no mileage of its own. oil_changes is 1 for every oil change, 2 for every second one, and so on.
- due "months": only a time is given ("once a month" is 1, "every 2 years" is 24). With "miles", fill months too if a time limit is given. first_months only if the first time differs.
- due "dashboard": only a dashboard code or message decides. "unknown": it is scheduled but you can't tell when.
- when: for "unknown" and "dashboard", copy the few words that say when ("When you stop for fuel", "Replace more frequently"). null if there are none.
- A line that only names a group ("Perform the multi-point inspection", "Inspect the following") is not an item. Its parts are, with the group's timing.
- Explanations and how-to pages repeat the schedule in other words. Never add an item from them when the schedule already has that part and action.
- severe_only: true when this timing applies only to severe, special, dusty, towing, off-road, taxi or police use. If a service has a normal AND a severe timing, give two items.
- only_for: the equipment, drivetrain, transmission or engine the row, its heading or its footnote limits it to ("All Wheel Drive only", "if equipped"). null for a normal part of this car.
- Leave out rows for a different engine, drivetrain, model or country than this vehicle, kilometers-only or non-U.S. schedules, specifications, how-to instructions, warranty terms and driving advice. If the vehicle's drivetrain is not stated, keep drivetrain rows and fill only_for.
- service: fill it only when the item is exactly one of these, including the action in capitals:
%s
- page is the number in the [PDF page N] label. quote is the row itself, copied exactly.
""" % R.lab(S14)
VERB = re.compile(r"(?i)\b(replace|change|renew|flush|inspect|check|rotate|adjust|clean|lubricate|grease|tighten|torque|re-?torque|top[- ]up|refill|drain|test|examine|measure|perform)\b")
BOOK = re.compile(r"(?i)\b(specification|see (page|section)|refer to|warranty|caution|warning|dealer will|contents|trademark|dispose)\b")


def words(t): return set(re.findall(r"[a-z]{3,}", (t or "").lower()))


def tidy(x):
    """One AI item in a safe shape, or None when it isn't one."""
    num = lambda k: int(x[k]) if isinstance(x.get(k), (int, float)) and not isinstance(x.get(k), bool) and x[k] > 0 else None
    say = lambda k: re.sub(r"\s+", " ", str(x[k])).strip() or None if isinstance(x.get(k), str) and x[k].strip().lower() not in ("null", "none", "") else None
    name, action = say("name"), str(x.get("action") or "").lower()
    if not name or action not in ACTIONS or not say("quote"): return None
    due = x.get("due") if x.get("due") in DUE else "unknown"
    ms = sorted({int(m) for m in x.get("milestones") or [] if isinstance(m, (int, float)) and m > 0})
    f, e = num("first_miles"), num("every_miles")
    if due == "miles" and not (f or e):
        if ms: f = ms[0]; e = ms[1] - ms[0] if len(ms) > 1 else ms[0]
        else: due = "unknown"
    if due == "months" and not num("months"): due = "unknown"
    k = x.get("service") if x.get("service") in S14 else None
    if k and action not in {"tire_rotation": ("rotate",), "brake_inspection": ("inspect",), "drive_belt": ("inspect", "replace")}.get(k, ("replace",)): k = None
    return {"name": name[:60], "action": action, "due": due, "first_miles": f or e, "every_miles": e or f, "milestones": ms, "months": num("months"), "first_months": num("first_months"),
            "oil_changes": num("oil_changes") or 1 if due == "oil_change" else None, "severe_only": x.get("severe_only") is True, "only_for": say("only_for"), "when": say("when"), "if_needed": say("if_needed"),
            "service": k, "page": num("page") or 0, "quote": say("quote")[:400]}


def listed(d): return [y for x in d.get("items") or [] if isinstance(x, dict) and (y := tidy(x))]


def groups(pages, size=10):
    """Parts small enough that a long schedule is not cut short. Each starts with the page before it, for headings that carry over."""
    return [pages[max(0, i - 1):i + size] for i in range(0, len(pages), size)]


def rows(doc, pages):
    """Both readers' lists. Every row gets an id that the merge has to account for."""
    head = f"Vehicle: {doc.car}\n\n{RULES}\nReply {{\"items\":[...]}}"
    def see(ps):
        c = [text(head)]
        for p in ps: c += [text(doc.label(p)), doc.image(p)]
        return listed(ask(IMG, c, 24000))
    def read(ps): return listed(ask(TXT, [text(head + "\n\n<document>\n" + "\n\n".join(f"{doc.label(p)}\n{doc.layout(p)}" for p in ps) + "\n</document>")], 24000))
    jobs = [(w, f, ps) for ps in groups(pages) for w, f in (("a", see), ("b", read))]
    with cf.ThreadPoolExecutor(6) as ex: got = list(ex.map(lambda j: j[1](j[2]), jobs))
    out, n = [], {"a": 0, "b": 0}
    for (w, _, _), xs in zip(jobs, got):
        for x in xs: n[w] += 1; out.append({"id": f"{w}{n[w]}", **x})
    if min(n.values()) == 0: raise RuntimeError("a reader listed no items, refusing to answer")
    return out


def brief(x): return {k: v for k, v in x.items() if v not in (None, [], False)}


def merge(doc, pages, rs):
    """One list from both. Returns the items, the rows left out with their reason, and the ids never accounted for."""
    cited = [p for p in pages if p in {r["page"] for r in rs}][:24] or pages[:24]
    page_text = "\n\n".join(f"{doc.label(p)}\n{doc.layout(p)}" for p in cited)
    import json
    rule = f"""Vehicle: {doc.car}

Two readers each listed the maintenance actions in this document. Combine them into one correct list. Join rows only when they are the same part AND the same action AND the same kind of driving. Where they differ, decide from the document. If the same part and action is listed with two timings for normal driving, keep the more frequent one and join the other into it. For a part found on several mileage pages, join its milestones.
Give each item "from": the ids of every row it covers. EVERY id must appear once, either in an item's "from" or in "left_out" with the reason: "not scheduled maintenance", "other vehicle", "not in the document" or "not U.S.".

{RULES}
Reply {{"items":[{{...,"from":["a1","b3"]}}],"left_out":[{{"id":"b7","reason":"..."}}]}}"""
    def go(part, kept=()):
        note = "\n\nAlready in the list (repeat an item, with the new ids in from, only if a row belongs to it):\n" + json.dumps([{"name": k["name"], "action": k["action"], "severe_only": k["severe_only"]} for k in kept]) if kept else ""
        d = ask(JUDGE, [text(rule + note + "\n\nRows:\n" + "\n".join(json.dumps(brief(r)) for r in part) + f"\n\n<document>\n{page_text}\n</document>")], 32000)
        ids = {r["id"] for r in part}; its = []
        for x in d.get("items") or []:
            if isinstance(x, dict) and (y := tidy(x)): its.append({**y, "from": [i for i in x.get("from") or [] if i in ids]})
        return its, {z["id"]: str(z.get("reason")) for z in d.get("left_out") or [] if isinstance(z, dict) and z.get("id") in ids}
    items, out = go(rs)
    for _ in range(2):
        seen = {i for x in items for i in x["from"]} | set(out)
        lost = [r for r in rs if r["id"] not in seen]
        if not lost: break
        more, left = go(lost, items); out.update(left)
        for x in more:
            old = next((y for y in items if same(x, y)), None)
            if old: old["from"] += x["from"]
            else: items.append(x)
    seen = {i for x in items for i in x["from"]} | set(out)
    return [x for x in items if x["from"]], out, [r["id"] for r in rs if r["id"] not in seen]


def same(x, y):
    return x["action"] == y["action"] and x["severe_only"] == y["severe_only"] and sq(x["name"]) == sq(y["name"]) and (x["only_for"] is None) == (y["only_for"] is None)


def leftovers(doc, pages, known):
    """Lines that read like scheduled work but that no item and no left-out row quotes."""
    quoted = {p: sq(" ".join(r["quote"] for r in known if abs(r["page"] - p) <= 1)) for p in pages}; out = []
    for p in pages:
        for raw in doc.layout(p).split("\n"):
            l = re.sub(r"\s+", " ", raw).strip(" •▪–-*☐□")
            if not 12 <= len(l) <= 220 or not VERB.search(l) or BOOK.search(l): continue
            lead = sq(re.split(r"\s{2,}| [XIR●•](?: |$)", l)[0])
            if len(lead) < 10 or lead[:28] in quoted[p]: continue
            if any(len(words(l) & words(r["quote"])) >= .75 * len(words(l)) for r in known if abs(r["page"] - p) <= 1): continue
            if lead not in {z["key"] for z in out}: out.append({"page": p, "line": l, "key": lead})
    return out


def ask_leftovers(doc, lines, items, out):
    """Is each of those lines already covered, not scheduled work, or a missed item? A line with no answer counts as unexplained."""
    import json
    new, open_ = [], list(lines)
    for _ in range(2):
        if not open_: break
        batch, open_ = open_, []
        for i in range(0, len(batch), 40):
            part = {f"L{i + n}": z for n, z in enumerate(batch[i:i + 40])}; ps = sorted({z["page"] for z in part.values()})
            d = ask(TXT, [text(f"""Vehicle: {doc.car}

These lines of the document are not in our list of maintenance actions. For each one answer "covered" (an item in the list is this action on this part, whatever its timing), "not_scheduled" (a heading, instruction, explanation, advice, or for another vehicle) or "missed" (scheduled maintenance that the list lacks; then add the item).

{RULES}
Our list: {json.dumps([f"{x['action']}: {x['name']}" for x in items])}

Left out on purpose, for the reason given (answer "not_scheduled" for these): {json.dumps(out)}

Lines:
""" + "\n".join(f"{k} (page {z['page']}): {z['line']}" for k, z in part.items()) + """

Reply {"lines":{"L0":"covered|not_scheduled|missed",...},"items":[{...}]}

<document>
""" + "\n\n".join(f"{doc.label(p)}\n{doc.layout(p)}" for p in ps) + "\n</document>")], 16000)
            said = d.get("lines") or {}; new += listed(d) if "missed" in said.values() else []
            open_ += [z for k, z in part.items() if said.get(k) not in ("covered", "not_scheduled", "missed")]
    return new, open_


def grid(doc, p, seen):
    with PDFL:
        if p not in seen:
            try: doc.p = doc.p or pdfium.PdfDocument(doc.f); seen[p] = columns.grid(doc.p, p)
            except Exception: seen[p] = ([], [])
    return seen[p]


def measured(ch, heads, quote, action):
    """Mileages the row is marked under, by position. The marks can sit beside a row's second or third line, so each part of the quote is tried, but only near the row."""
    ws = re.findall(r"\S+", quote or ""); key = re.sub(r"\W", "", quote or "")[:16].lower()
    idx = [i for i, c in enumerate(ch) if c[0].isalnum()]; flat = "".join(ch[i][0] for i in idx).lower()
    if len(flat) != len(idx) or len(key) < 5: return []
    for m in re.finditer(re.escape(key), flat):
        y = ch[idx[m.start()]][2]; near = [c for c in ch if y - 40 <= c[2] <= y + 6]
        for i in range(min(len(ws), 30)):
            # a row can hold both inspections (I) and replacements (R)
            g = [x for only in (columns.MARK, {"R"} if action == "replace" else {"I"}) for x in columns.marked(near, heads, " ".join(ws[i:i + 8]), only)]
            g = [x for x in g if all(1000 <= v <= 300000 for v in x)]
            if g: return g
    return []


def follows(ms, f, e): return bool(ms) and ms[0] == f and (len(ms) == 1 or f + e in ms)


def one_row(a, b):
    """The same guide row, even when one copy of it was cut short."""
    a, b = sorted((sq(a), sq(b)), key=len)
    return len(a) > 14 and (a == b or len(a) >= 30 and len(a) >= .6 * len(b) and b.startswith(a))


def timing(doc, pages, x, rs, seen):
    """The item's mileage, and whether two independent things support it: another reader, the measured marks, or the mileage written in the row."""
    # two parts named in one row ("front suspension, tie rod ends, boot seals") share that row's marks
    row = lambda r: r["page"] == x["page"] and r["action"] == x["action"] and r["severe_only"] == x["severe_only"] and one_row(r["quote"], x["quote"])
    from_ = [r for r in rs if r["due"] == "miles" and (r["id"] in x.get("from", []) or row(r))]
    ok = [t for t in ([x] if x["due"] == "miles" else []) + from_
          if proof(doc, pages, {"v": ["mi", t["first_miles"], t["every_miles"]], "raw": {"page": t["page"], "quote": t["quote"], "milestones": t["milestones"]}})]
    if not ok: return None, False
    val = lambda t: (t["first_miles"], t["every_miles"])
    said = [t for t in ok if f"{t['first_miles']:,}" in t["quote"] or f"{t['every_miles']:,}" in t["quote"]]
    marks = [] if doc.web or said else measured(*grid(doc, x["page"], seen), x["quote"], x["action"])
    if marks:
        ok = [t for t in ok if any(follows(m, *val(t)) for m in marks)]
        return (ok[0], True) if ok else (None, False)
    if said: return said[0], True
    who = {r["id"][0] for r in from_ if val(r) == val(ok[0])}
    return ok[0], len(who) > 1


def third_look(doc, xs):
    """For a mileage only one reader gave: another AI reads the mark columns from the picture, without being told the answer."""
    import json
    if not xs: return {}
    out = {}
    for p in sorted({x["page"] for x in xs}):
        part = {f"Q{i}": x for i, x in enumerate(xs) if x["page"] == p}
        d = ask(JUDGE, [text(f"Vehicle: {doc.car}\nFor each row below, give the miles at which the document schedules it: EVERY mileage column it is marked under (use the miles heading, not km, months or years; columns may be in thousands), or the mileage its heading or page is for.\n"
                             + "\n".join(f"{k}: {x['quote']}" for k, x in part.items()) + '\nReply {"Q0":{"first_miles":int|null,"every_miles":int|null,"milestones":[int]},...}'), text(doc.label(p)), doc.image(p)], 6000)
        for k, x in part.items():
            z = d.get(k) if isinstance(d.get(k), dict) else {}; out[id(x)] = tidy({**x, **{q: z.get(q) for q in ("first_miles", "every_miles", "milestones")}, "due": "miles"}) or {}
    return out


def prove(doc, pages, x, rs, seen):
    """Code decides whether an item is really in the guide. Its mileage is settled by timing()."""
    here = lambda r: proof(doc, pages, {"v": ["quote"], "raw": {"page": r["page"], "quote": r["quote"]}})
    if not here(x):
        r = next((r for r in rs if r["id"] in x.get("from", []) and here(r)), None)
        if not r: return None, "wording not found in the guide"
        x = {**x, "page": r["page"], "quote": r["quote"]}
    if x["when"] and sq(x["when"]) not in sq(" ".join(doc.plain[q - 1] for q in range(max(1, x["page"] - 1), min(len(doc.plain), x["page"] + 1) + 1))): x = {**x, "when": None}
    if x["due"] not in ("miles", "unknown"): return x, None
    t, sure = timing(doc, pages, x, rs, seen)
    if not t: return {**x, "due": "unknown", "why_unknown": "mileage could not be confirmed"}, None
    return {**x, "due": "miles", **{k: t[k] for k in ("first_miles", "every_miles", "milestones")}, "months": x["months"] or t["months"], "sure": sure}, None


DRIVE = re.compile(r"(?i)all[- ]wheel[- ]drive|four[- ]wheel[- ]drive|\b(awd|4wd|4x4|4matic|quattro|xdrive)\b")


def fits(doc, x):
    """False for a row that can't belong to this car, going only by facts three AIs agreed on."""
    o, f = x["only_for"] or "", doc.facts
    if DRIVE.search(o) and not re.search(r"(?i)2wd|two[- ]wheel", o) and f.get("drive") == ["2wd"]: return False
    if re.search(r"(?i)\bmanual trans", o) and f.get("transmissions") and "manual" not in f["transmissions"]: return False
    if re.search(r"(?i)timing belt", x["name"]) and f.get("timing") in ("chain", "gears"): return False
    return True


KNOW = "Answer from your own knowledge of this car. A wrong fact does harm; saying you do not know does not. Reply with JSON only."


def settle(doc, items):
    """Does each row belong to this car? Two AIs leave out rows from a section for another model. Conditions ("vehicles with four wheel disc brakes")
    are about the car, not the document: only when three AIs say the same is a condition dropped, or its row left out. Otherwise it stays and the app shows it."""
    if not items: return
    ps = sorted({x["page"] for x in items}); has = [x for x in items if x["only_for"]]
    def other(m):
        out = set()
        for i in range(0, len(ps), 12):
            part = ps[i:i + 12]; ids = [n for n, x in enumerate(items) if x["page"] in part]
            d = ask(m, [text(f"""U.S. market. Vehicle: {doc.car}

Below are rows of a maintenance guide, and its pages. Some guides have separate sections, tables or footnotes for other models or engines. For each page, first say which vehicles its rows are for, going by headings on it or carried over from the page before. Then list in "other" the ids of rows that are ONLY for a different model, generation or engine than this vehicle. Not rows that merely have a condition, and not rows you are unsure about.

Rows:
""" + "\n".join(f"R{n} (page {items[n]['page']}): {items[n]['quote'][:160]}" for n in ids) + """

Reply {"pages":{"12":"which vehicles"},"other":["R3"]}

<document>
""" + "\n\n".join(f"{doc.label(p)}\n{doc.layout(p)}" for p in part) + "\n</document>")], 12000)
            out |= {int(r[1:]) for r in d.get("other") or [] if re.fullmatch(r"R\d+", str(r)) and int(r[1:]) in ids}
        return out
    def known(m):
        got = {}
        for i in range(0, len(has), 30):
            d = R._ask(m, f"""Say what this exact car has, as sold in the U.S. that model year.
Vehicle: {doc.car}

A maintenance guide limits these rows to cars that meet a condition. For each, first state in a few words what this car has, in the version given, for the part the row is about. Then answer:
"always": every one of them left the factory meeting it. "never": none of them did. "some": it differs between cars of this version (an option, a choice of drivetrain or transmission, how it is used, something that may happen to it), or you do not know the fact.
"Drivetrain not stated" means nobody told us, not that it varies: if this version came with only one drivetrain, say so and answer from that. "If equipped" and "all applicable vehicles" are about the part the row names.

""" + "\n".join(f"C{n}: condition: {x['only_for']} | row: {x['action']} {x['name']}" for n, x in enumerate(has[i:i + 30], i)) + '\n\nReply {"C0":{"has":"short fact","answer":"always|never|some"},...}', KNOW, 6000)
            got |= {k: v.get("answer") for k, v in d.items() if isinstance(v, dict)}
        return got
    with cf.ThreadPoolExecutor(5) as ex:
        a, b = ex.submit(other, TXT), ex.submit(other, JUDGE); ks = [ex.submit(known, m) for m in (IMG, TXT, JUDGE)] if has else []
        gone = a.result() & b.result(); said = []
        for k in ks:
            try: said.append(k.result())
            except Exception: said.append({})       # no answer settles nothing
    for n in gone: items[n]["never"] = True
    for n, x in enumerate(has):
        v = {k.get(f"C{n}") for k in said}
        if v == {"always"}: x["condition_met"] = x["only_for"]; x["only_for"] = None
        elif v == {"never"}: x["never"] = True


VISIT = ("due", "first_miles", "every_miles", "milestones", "oil_changes", "page", "quote")


def by_visit(items, rs):
    """A check the guide asks for once a month AND at an oil change or a mileage keeps the visit too. The app goes by miles, so work joined
    into a monthly row would disappear from every visit. Same part: the row takes the visit's timing. Another name: it gets its own row."""
    byid, out = {r["id"]: r for r in rs}, []
    for x in items:
        # one row per name, and "at every oil change" before a mileage
        more = sorted((r for i in x["from"] if (r := byid.get(i)) and r["due"] in ("oil_change", "miles") and r["action"] == x["action"] and r["severe_only"] == x["severe_only"]),
                      key=lambda r: (r["due"] != "oil_change", sq(r["name"]) != sq(x["name"]))) if x["due"] == "months" else []
        own = next((r for r in more if sq(r["name"]) == sq(x["name"])), None)
        if own: x = {**x, **{k: own[k] for k in VISIT}}
        out.append(x)
        if own: continue
        for r in more:
            if any(same(r, y) or r["due"] == y["due"] and r["action"] == y["action"] and r["severe_only"] == y["severe_only"] and one_row(r["quote"], y["quote"]) for y in out + items): continue
            out.append({**{k: v for k, v in r.items() if k != "id"}, "from": [r["id"]]})
    return out


def read_items(doc, pages):
    rs = rows(doc, pages); items, out, lost = merge(doc, pages, rs)
    byid = {r["id"]: r for r in rs}; dropped = {(sq(byid[i]["name"]), byid[i]["action"]): w for i, w in out.items()}
    new, open_ = ask_leftovers(doc, leftovers(doc, pages, rs), items, sorted({f"{byid[i]['action']}: {byid[i]['name']} ({w})" for i, w in out.items()}))
    for x in new:
        if (sq(x["name"]), x["action"]) in dropped: continue
        if not any(x["action"] == y["action"] and x["severe_only"] == y["severe_only"] and sq(x["name"]) == sq(y["name"]) for y in items): items.append({**x, "from": []})
    keep, gone, seen = [], [], {}
    for x in by_visit(items, rs):
        y, why = prove(doc, pages, x, rs, seen)
        if y and not fits(doc, y): y, why = None, "other vehicle"
        if not y: gone.append({"name": x["name"], "action": x["action"], "quote": x["quote"], "reason": why}); continue
        if any(same(y, k) for k in keep): continue
        keep.append(y)
    settle(doc, keep)
    gone += [{"name": x["name"], "action": x["action"], "quote": x["quote"], "reason": "other vehicle"} for x in keep if x.get("never")]; keep = [x for x in keep if not x.get("never")]
    weak = [x for x in keep if x["due"] == "miles" and not x.pop("sure", True)]; look = third_look(doc, weak)
    for x in weak:
        z = look[id(x)]
        if not z or not (z["milestones"] and follows(z["milestones"], x["first_miles"], x["every_miles"]) or (z["first_miles"], z["every_miles"]) == (x["first_miles"], x["every_miles"])):
            x.update(due="unknown", why_unknown="only one reader found this mileage")
    for x in keep:
        if x["due"] == "unknown": x.update(first_miles=None, every_miles=None, milestones=[])
    end = max([m for x in keep for m in x["milestones"]] or [0]); flat = re.sub(r"\s+", " ", " ".join(doc.plain[p - 1] for p in pages))
    for x in keep:          # marked once although the table goes on past its second time, and no wording says "every"
        m = x["first_miles"]
        x["once"] = x["due"] == "miles" and len(x["milestones"]) == 1 and m == x["every_miles"] and 2 * m <= end and f"{m:,}" not in x["quote"] and not re.search(rf"(?i)\b(every|each)\b[^.]{{0,40}}{m:,}", flat)
    real = [g for g in gone if g["reason"] != "other vehicle"]
    return {"rows": rs, "items": keep, "left_out": [{**next(brief(r) for r in rs if r["id"] == i), "reason": w} for i, w in out.items()],
            "not_proven": gone, "unaccounted": [brief(r) for r in rs if r["id"] in lost], "unexplained_lines": open_, "complete": not (lost or open_ or real)}


# ---- From readings to what the app gets ----
CATEGORY = [("brakes", r"brake"), ("tires", r"\bt(i|y)re|wheel"), ("belts", r"\bbelt"), ("battery", r"battery|terminal"), ("filters", r"filter|air cleaner"), ("ignition", r"spark|ignition"),
            ("cooling", r"cool|radiator|antifreeze"), ("transmission", r"transmission|transaxle|cvt|differential|axle fluid|transfer|clutch"), ("suspension", r"suspension|ball joint|tie rod|shock|strut|steering|control arm|cv joint|boot|half ?shaft|drive ?shaft|propeller"),
            ("exhaust", r"exhaust|muffler|catalytic"), ("electrical", r"light|lamp|horn|wiper|electric"), ("fluids", r"fluid|washer|refrigerant"), ("engine", r"engine|pcv|valve|vapor|evap|fuel|throttle|turbo|hose")]


def category(name): return next((c for c, r in CATEGORY if re.search(r, name, re.I)), "general")


def public(reading, services):
    """The items the 14 main services don't already say, in the shape the app uses. A main service was checked more times, so its mileage wins."""
    out, services = [], dict(services); its = reading["items"]; asked = collections.Counter(x["if_needed"] for x in its if x["if_needed"])
    belts = {x["action"] for x in its if x["service"] == "drive_belt" and not x["severe_only"]}
    if belts == {"replace"} and "drive_belt" in services: services["drive_belt"] = {**services["drive_belt"], "action": "replace"}
    for x in its:
        k = x["service"] or ("engine_oil" if x["action"] == "replace" and re.fullmatch(r"(?i)(engine )?oil(( and| &)? filter)?", x["name"]) else None)
        done = services.get(k) if k else None
        if done and not x["severe_only"] and done.get("due") not in (None, "unknown", "not_scheduled"):
            if k != "drive_belt" or x["action"] == done.get("action", "inspect"): continue
        o = {"name": x["name"], "action": x["action"], **({"service": k} if k else {}), "category": category(x["name"]), "due": x["due"], "page": x["page"], "quote": x["quote"]}
        if x["due"] == "miles":
            o.update(first_miles=x["first_miles"], every_miles=None if x.get("once") else x["every_miles"], every_months=x["months"])
            if x.get("once"): o["one_time"] = True
        elif x["due"] == "months": o.update(every_months=x["months"], first_months=x["first_months"])
        elif x["due"] == "oil_change": o["oil_changes"] = x["oil_changes"]
        if x["when"] and x["due"] in ("unknown", "dashboard"): o["when"] = x["when"]
        if x["severe_only"]: o["severe_only"] = True
        if x["only_for"]: o["only_for"] = x["only_for"]
        if x["if_needed"] and asked[x["if_needed"]] < 5: o["if_needed"] = x["if_needed"]
        out.append(o)
    return out, services


def with_oil(items, services):
    """"At every oil change" gets the oil change's own mileage, so it lands on the same visits. It stays marked as oil_change.
    With no oil mileage it has none either, and the app lists it with the oil change it shows."""
    oil = services.get("engine_oil") or {}; n = oil.get("every_miles") if oil.get("due") == "miles" else None; out = []
    for x in items:
        if x["due"] == "oil_change":
            k = x.get("oil_changes") or 1
            x = {**x, "first_miles": n * k, "every_miles": n * k} if n else {a: b for a, b in x.items() if a not in ("first_miles", "every_miles")}
        out.append(x)
    return out


def alike(x, y):
    return x["action"] == y["action"] and bool(x.get("severe_only")) == bool(y.get("severe_only")) and (sq(x["name"]) == sq(y["name"]) or difflib.SequenceMatcher(None, sq(x["quote"]), sq(y["quote"])).ratio() > .85 and difflib.SequenceMatcher(None, sq(x["name"]), sq(y["name"])).ratio() > .5)


def extract(doc, pages):
    """read_items, tried twice. If it can't be done the 14 main services are still worth saving: the car is then labeled as possibly incomplete."""
    for a in range(2):
        try: return read_items(doc, pages)
        except Exception as e:
            if "spending limit" in str(e): raise
            why = repr(e)[:300]
    return {"rows": [], "items": [], "left_out": [], "complete": False, "error": why}


TIMING = ("due", "first_miles", "every_miles", "one_time", "every_months", "first_months", "oil_changes")


def agree(lists):
    """From the years around this one: an item is kept as it is when every guide says the same. Otherwise it stays, without a mileage."""
    if len(lists) < 2: return [dict(x) for x in lists[0]] if lists else []
    a, b = lists; out, used = [], set()
    for x in a:
        i = next((i for i, y in enumerate(b) if i not in used and alike(x, y)), None)
        if i is not None: used.add(i)
        ok = i is not None and all(x.get(k) == b[i].get(k) for k in TIMING)
        out.append(dict(x) if ok else {**{k: v for k, v in x.items() if k not in TIMING}, "due": "unknown"})
    return out + [{**{k: v for k, v in y.items() if k not in TIMING}, "due": "unknown"} for i, y in enumerate(b) if i not in used]
