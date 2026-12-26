import json, os, re, sys, urllib.request, itertools
from concurrent.futures import ThreadPoolExecutor
OUT = sys.argv[1]; ver = lambda i: tuple(int(x) for x in re.findall(r"\d+", i))
def post(u, b, h):
    r = urllib.request.Request(u, json.dumps(b).encode() if b else None, {"content-type": "application/json", **h})
    return json.load(urllib.request.urlopen(r, timeout=240))
OH = {"authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}; GH = {"x-goog-api-key": os.environ["GEMINI_LAB_API_KEY"]}
AH = {"x-api-key": os.environ["CLAUDE_LAB_API_KEY"], "anthropic-version": "2023-06-01"}; GB = "https://generativelanguage.googleapis.com/v1beta/"
GM = max((x["id"] for x in post("https://api.openai.com/v1/models", None, OH)["data"] if re.fullmatch(r"gpt-\d+(?:\.\d+)?", x["id"])), key=ver)
EM = max((x["name"] for x in post(GB + "models?pageSize=1000", None, GH)["models"] if re.fullmatch(r"models/gemini-[\d.]+-pro(-preview)?", x["name"])), key=ver)
CM = "claude-opus-5-6"
def ask(m, p):
    if m == GM: return "".join(c.get("text", "") for o in post("https://api.openai.com/v1/responses", {"model": m, "input": p}, OH)["output"] for c in (o.get("content") or []) if c.get("type") == "output_text")
    if m == EM: return "".join(x.get("text", "") for x in post(GB + m + ":generateContent", {"contents": [{"parts": [{"text": p}]}]}, GH)["candidates"][0]["content"]["parts"])
    return "".join(c.get("text", "") for c in post("https://api.anthropic.com/v1/messages", {"model": m, "max_tokens": 4000, "messages": [{"role": "user", "content": p}]}, AH)["content"] if c.get("type") == "text")
# The right answers, worked out here and not by any model
M = lambda s: int(s.split(":")[0]) * 60 + int(s.split(":")[1]); T = lambda n: f"{n//60}:{n%60:02d}"
free = {"Ana": ["9:00-10:15", "13:00-15:30", "17:00-18:00"], "Ben": ["9:45-11:00", "14:15-16:00"], "Cleo": ["10:00-10:20", "12:00-14:30", "15:00-15:45"]}
ok = lambda s: all(any(M(w.split("-")[0]) <= s and s + 30 <= M(w.split("-")[1]) for w in v) for v in free.values())
SLOT = next(s for s in range(0, 1440, 5) if ok(s)); print("LAB | right slot", T(SLOT), T(SLOT + 30))
need, home = {"flour": 300, "egg": 3, "milk": 750, "butter": 80, "tomato": 800, "onion": 2, "garlic": 1}, {"flour": 200, "egg": 4, "onion": 1, "milk": 500}
BUY = {k: v - home.get(k, 0) for k, v in need.items() if v > home.get(k, 0)}; print("LAB | right list", BUY)
def calendar(a):
    l = [x for x in a.replace("*", "").split("\n") if x.strip()]; t = a.lower()
    return len(l) == 4 and bool(re.search(r"\b8(th)?\b.{0,5}jan|jan\w*.{0,2}\s8\b|0?1[-/]0?8|0?8[-./]0?1", t)) and "16:15" in l[1] and "17:00" in l[2] and "12 mill street" in l[3].lower() and "park road" not in t and "7 jan" not in t
def shopping(a):
    got = {}
    for x in (x for x in a.replace("*", "").split("\n") if x.strip()):
        n = re.search(r"\d+", x); k = [w for w in need if w in x.lower()]
        if not n or len(k) != 1 or k[0] in got: return False
        got[k[0]] = int(n[0])
    return got == BUY
def meeting(a): return [M(x) for x in re.findall(r"\b\d{1,2}:\d\d\b", a)] == [SLOT, SLOT + 30]
JOBS = {"calendar": calendar, "shopping": shopping, "meeting": meeting}
def one(x):
    m, j, n = x
    try: a = ask(m, open(j + ".txt").read().strip())
    except Exception as e: return m, j, n, None, "NO ANSWER " + str(e)[:200]
    return m, j, n, JOBS[j](a), a
R = list(ThreadPoolExecutor(6).map(one, itertools.product((GM, EM, CM), JOBS, range(1, 6))))
for m, j, n, k, a in R: print("LAB |", m, "|", j, n, "| pass", k, "|", a.strip().replace("\n", " / "))
for m in (GM, EM, CM):
    for j in JOBS:
        r = [k for mm, jj, _, k, _ in R if (mm, jj) == (m, j)]; print("VERDICT |", m, "|", j, "|", sum(bool(x) for x in r), "of", len(r), "| no answer", r.count(None))
