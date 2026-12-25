"""Measures, by position on the page, which mileage columns a table row is marked under. No AI."""
import re
MARK = set("RIXP●•○✓✔@CASLT■◆xûü") | {"\uf0fc", "\uf0b7", "\uf06c"}


def grid(pdf, n):
    """Every character with its position, and every row of rising mileages that could be a table heading."""
    pg = pdf[n - 1]; t = pg.get_textpage(); rot = pg.get_rotation(); ch = []
    for i in range(t.count_chars()):
        c = t.get_text_range(i, 1); l, b, r, u = t.get_charbox(i)
        if rot == 90: l, b, r, u = b, -r, u, -l
        elif rot == 270: l, b, r, u = -u, l, -b, r
        ch.append((c if len(c) == 1 else " ", (l + r) / 2, (b + u) / 2))
    s = "".join(c[0] for c in ch); flat, up = [], []
    for m in re.finditer(r"(?<![\d,.])(\d{1,3}(?:,\d{3})+|\d{1,3}(?:\.\d)?)(?![\d,])", s):
        k = ch[m.start():m.end()]; v = float(m[1].replace(",", "")); v = v if v >= 1000 else v * 1000
        xs, ys = [c[1] for c in k], [c[2] for c in k]; at = (v, sum(xs) / len(k), sum(ys) / len(k))
        flat.append(at)
        if "," in m[1] and max(xs) - min(xs) < 4 and max(ys) - min(ys) > 6: up.append(at)      # printed sideways
    heads = []
    for nums, tol in ((up, 14), (flat, 5)):
        left = sorted(nums, key=lambda z: -z[2])
        while left:
            y = left[0][2]; row = sorted([z for z in left if abs(z[2] - y) <= tol], key=lambda z: z[1]); left = [z for z in left if abs(z[2] - y) > tol]
            best = []
            for i in range(len(row)):
                run = [row[i]]
                for z in row[i + 1:]:
                    if z[0] > run[-1][0] and z[1] > run[-1][1] + 4: run.append(z)
                    elif tol == 5: break
                if len(run) > len(best): best = run
            if best and best[0][0] == 1000: best = best[1:]          # the "x 1,000" label
            if len(best) < 5: continue
            line = "".join(c[0] for c in ch if abs(c[2] - y) <= 3 and c[1] < best[0][1]).lower()
            if tol == 5 and ("month" in line or "year" in line or ("km" in line and "mi" not in line)): continue
            heads.append(best)
    return ch, heads


def marked(ch, heads, quote, only=MARK):
    """Mileages under which the quoted row is marked, one list per possible heading."""
    words = re.sub(r"\W", "", re.split(r"\s{3,}", quote or "")[0])[:16].lower(); out = []
    if len(words) < 5 or not heads: return out
    idx = [i for i, c in enumerate(ch) if c[0].isalnum()]; flat = "".join(ch[i][0] for i in idx).lower()
    if len(flat) != len(idx): return out
    for m in re.finditer(re.escape(words), flat):
        y = ch[idx[m.start()]][2]
        for h in heads:
            if h[0][2] < y: continue
            gap = min(b[1] - a[1] for a, b in zip(h, h[1:])); got = set()
            for i, c in enumerate(ch):
                if c[0] in only and abs(c[2] - y) <= 5 and h[0][1] - gap / 2 < c[1] < h[-1][1] + gap / 2:
                    if (ch[i - 1][0] if i else " ").islower() or (ch[i + 1][0] if i + 1 < len(ch) else " ").islower(): continue
                    got.add(int(min(h, key=lambda z: abs(z[1] - c[1]))[0]))
            if got and sorted(got) not in out: out.append(sorted(got))
    return out


def disagrees(ch, heads, quote, first, every):
    """The measured mileages if they contradict the answer, else None."""
    seen = []
    for only in (MARK, {"R"}):
        g = marked(ch, heads, quote, only)
        if any(x[0] == first and (len(x) == 1 or first + every in x) for x in g): return None
        seen = g or seen
    return seen or None
