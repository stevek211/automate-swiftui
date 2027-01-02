"""Shared pieces: settings, spending limit, and the Perplexity calls."""
import fcntl, json, os, re, sys, threading, time, urllib.error, urllib.request

try:
    import certifi
    os.environ["SSL_CERT_FILE"] = certifi.where()   # an up-to-date list of trusted certificates; checks stay on
except ImportError:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
WORK = os.path.join(HERE, "work")          # downloaded guides and raw readings, not committed
FILES = os.path.join(WORK, "files")
LIBRARY = os.path.join(HERE, "library")    # one clean file per car
os.makedirs(FILES, exist_ok=True); os.makedirs(LIBRARY, exist_ok=True)
DOM = json.load(open(os.path.join(HERE, "brands.json")))   # official websites, per brand

READ_IMAGE, READ_TEXT, THIRD, PICK_PAGES = "google/gemini-3.8-flash", "openai/gpt-6.1-terra", "anthropic/claude-sonnet-5-6", "openai/gpt-6-luna"
LEDGER = os.path.join(WORK, "spend.json")
LOCK, GATE = threading.Lock(), threading.Semaphore(8)
cap = [0.0]                                 # total this run may reach, set by build_guides.py
_key = [None]
on_spend = [None]                           # called with each amount spent (the lookup service keeps the day's total in the database)
on_refused = [None]                         # called with why, when the AI service refuses our key, has no credit left or stays down
unanswered = [0]                            # questions the AI service never answered: a car looked up meanwhile must not be saved


def key():
    if not _key[0]:
        _key[0] = os.environ.get("PERPLEXITY_API_KEY") or re.search(
            r"^PERPLEXITY_API_KEY=(\S+)", open(os.path.join(HERE, "service.env")).read(), re.M).group(1)
    return _key[0]


def spend(x=0.0):
    with LOCK, open(LEDGER + ".lock", "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)           # several builds may run at once
        d = json.load(open(LEDGER)) if os.path.exists(LEDGER) else 0.0
        if x:
            d += x
            json.dump(d, open(LEDGER, "w"))
    if x and on_spend[0]: on_spend[0](x)
    return d


def post(url, body):
    if spend() > cap[0]:
        unanswered[0] += 1
        raise RuntimeError("spending limit reached")
    err = ""
    for a in range(8):
        try:
            with GATE:
                q = urllib.request.Request(url, json.dumps(body).encode(), {"Authorization": "Bearer " + key(), "Content-Type": "application/json", "User-Agent": "guide-library"})
                return json.load(urllib.request.urlopen(q, timeout=240))
        except urllib.error.HTTPError as e:
            err = f"HTTP {e.code} {e.read()[:200]}"
            if e.code not in (429, 500, 502, 503, 504):
                if e.code in (401, 402, 403):
                    unanswered[0] += 1
                    if on_refused[0]: on_refused[0](err)
                break
        except Exception as e:
            err = repr(e)[:200]
        time.sleep(min(30, 3 * (a + 1)))
    else:
        unanswered[0] += 1
        if on_refused[0]: on_refused[0](err)
    raise RuntimeError(err)


def ask(model, content, rules, maxout=9000):
    """One question to one model; returns its JSON answer."""
    for a in range(3):
        r = post("https://api.perplexity.ai/v1/agent", {"model": model, "max_output_tokens": maxout, "store": False, "reasoning": {"effort": "low"}, "instructions": rules, "input": content})
        spend(r["usage"]["cost"]["total_cost"])
        t = "".join(c.get("text", "") for o in r["output"] if o["type"] == "message" for c in o["content"])
        try:
            return json.loads(re.search(r"\{.*\}", t, re.S).group(0))
        except Exception:
            pass
    raise RuntimeError(model + ": no usable answer")
