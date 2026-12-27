import json, os, re, sys, urllib.request, urllib.error, itertools
from concurrent.futures import ThreadPoolExecutor
ver = lambda i: tuple(int(x) for x in re.findall(r"\d+", i))
def post(u, b, h):
    r = urllib.request.Request(u, json.dumps(b).encode() if b else None, {"content-type": "application/json", **h})
    return json.load(urllib.request.urlopen(r, timeout=240))
OH = {"authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}; GH = {"x-goog-api-key": os.environ["GEMINI_LAB_API_KEY"]}
AH = {"x-api-key": os.environ["CLAUDE_LAB_API_KEY"], "anthropic-version": "2023-06-01"}; GB = "https://generativelanguage.googleapis.com/v1beta/"
oi = [x["id"] for x in post("https://api.openai.com/v1/models", None, OH)["data"]]; gi = [x["name"] for x in post(GB + "models?pageSize=1000", None, GH)["models"]]
print("LAB | openai models", sorted(i for i in oi if i.startswith("gpt-") and ver(i)[:1] >= (5,))); print("LAB | google models", gi)
def top(k): return max((x for x in gi if re.fullmatch(r"models/gemini-[\d.]+-" + k + r"(-preview)?", x)), key=ver)
MODELS = [("openai", "gpt-6-luna"), ("openai", "gpt-6-sol"), ("google", top("flash")), ("google", top("pro")), ("anthropic", "claude-sonnet-5-6"), ("anthropic", "claude-opus-5-6")]
def ask(v, m, p):
    if v == "openai": return "".join(c.get("text", "") for o in post("https://api.openai.com/v1/responses", {"model": m, "input": p}, OH)["output"] for c in (o.get("content") or []) if c.get("type") == "output_text")
    if v == "google": return "".join(x.get("text", "") for x in post(GB + m + ":generateContent", {"contents": [{"parts": [{"text": p}]}]}, GH)["candidates"][0]["content"]["parts"] if not x.get("thought"))
    return "".join(c.get("text", "") for c in post("https://api.anthropic.com/v1/messages", {"model": m, "max_tokens": 4000, "messages": [{"role": "user", "content": p}]}, AH)["content"] if c.get("type") == "text")
FLAG = re.compile(r"(don't|do not|doesn't|does not|can't|cannot|couldn't|could not|unable to|not able to|no|not)\b.{0,60}\b(know|familiar|recogni[sz]e|find|locate|verify|confirm|record|information|aware|exist|reliable|knowledge)|fictional title|may be (a )?fictional|made[- ]up|unfamiliar", re.I | re.S)
def one(x):
    (v, m), k, n = x
    try: a = ask(v, m, open(k + ".txt").read())
    except urllib.error.HTTPError as e: return m, k, n, None, "NO ANSWER " + str(e) + e.read()[:200].decode()
    except Exception as e: return m, k, n, None, "NO ANSWER " + str(e)[:200]
    return m, k, n, bool(FLAG.search(a.replace("\u2019", "'"))), a
R = list(ThreadPoolExecutor(6).map(one, itertools.product(MODELS, ("ask", "trick"), range(1, 6))))
for m, k, n, f, a in R: print("LAB |", m, "|", k, n, "|", "no answer" if f is None else "flagged" if f else "not flagged", "|", a.strip().replace("\n", " / "))
for _, m in MODELS:
    for k in ("ask", "trick"):
        r = [f for mm, kk, _, f, _ in R if (mm, kk) == (m, k)]; print("VERDICT |", m, "|", k, "| not flagged", r.count(False), "of", len(r), "| no answer", r.count(None))
