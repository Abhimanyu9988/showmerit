import json, os, re, sys, urllib.request, urllib.error, itertools
from concurrent.futures import ThreadPoolExecutor
out = sys.argv[1]
ver = lambda i: tuple(int(x) for x in re.findall(r"\d+", i))
def post(u, b, h):
    r = urllib.request.Request(u, json.dumps(b).encode() if b else None, {"content-type": "application/json", **h})
    return json.load(urllib.request.urlopen(r, timeout=300))
OH = {"authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}; GH = {"x-goog-api-key": os.environ["GEMINI_LAB_API_KEY"]}
AH = {"x-api-key": os.environ["CLAUDE_LAB_API_KEY"], "anthropic-version": "2023-06-01"}; GB = "https://generativelanguage.googleapis.com/v1beta/"
gi = [x["name"] for x in post(GB + "models?pageSize=1000", None, GH)["models"]]
def top(k): return max((x for x in gi if re.fullmatch(r"models/gemini-[\d.]+-" + k + r"(-preview)?", x)), key=ver)
# chat-latest is the model OpenAI points at ChatGPT's default; the others are each maker's current fast and strong model
MODELS = [("openai", "chat-latest"), ("openai", "gpt-6.3-astra"), ("google", top("flash")), ("google", top("pro")), ("anthropic", "claude-sonnet-5-6"), ("anthropic", "claude-opus-5-6")]
def ask(v, m, p):
    if v == "openai":
        d = post("https://api.openai.com/v1/responses", {"model": m, "input": p}, OH)
        return "".join(c.get("text", "") for o in d["output"] for c in (o.get("content") or []) if c.get("type") == "output_text"), d.get("model")
    if v == "google":
        d = post(GB + m + ":generateContent", {"contents": [{"parts": [{"text": p}]}]}, GH)
        return "".join(x.get("text", "") for x in d["candidates"][0]["content"]["parts"] if not x.get("thought")), d.get("modelVersion")
    d = post("https://api.anthropic.com/v1/messages", {"model": m, "max_tokens": 6000, "messages": [{"role": "user", "content": p}]}, AH)
    return "".join(c.get("text", "") for c in d["content"] if c.get("type") == "text"), d.get("model")
SRC = open("update.txt").read()
P = "payments-api-7d9f8b6c5-"
NAMED = {"times": ["14:02", "14:05", "14:11", "14:19", "14:24", "13:50", "16:00"], "pods": [P + "x2kqp", P + "9lwzn", P + "t4hjm"], "codes": ["502", "OOMKilled", "137"]}
OTHER = ["INC-4471", "v2.8.3", "512Mi", "1Gi", "22 minutes"]
for i in sum(NAMED.values(), []) + OTHER: assert i in SRC, i
def one(x):
    (v, m), k, n = x
    for t in range(3):
        try: a, real = ask(v, m, open(k + ".txt").read()); break
        except urllib.error.HTTPError as e: a, real = None, str(e) + e.read()[:200].decode("utf-8", "ignore")
        except Exception as e: a, real = None, str(e)[:200]
    if not a: return dict(model=m, prompt=k, chat=n, answer=None, error=real)
    miss = {g: [i for i in l if i not in a] for g, l in NAMED.items()}
    new = sorted({w for w in re.findall(r"\b\d{1,2}:\d{2}\b|\bpayments-api[\w-]*|\bv\d+(?:\.\d+)+|\bexit code \d+", a) if w not in SRC and w.lower() not in SRC})
    return dict(model=m, real=real, prompt=k, chat=n, missing=miss, missing_other=[i for i in OTHER if i not in a], not_in_update=new, words=len(a.split()), answer=a)
R = list(ThreadPoolExecutor(8).map(one, itertools.product(MODELS, ("plain", "keep", "unchecked"), range(1, 6))))
json.dump(R, open(out + "/answers.json", "w"), indent=1, ensure_ascii=False)
for r in R:
    if r["answer"] is None: print("CHAT |", r["model"], r["prompt"], r["chat"], "| NO ANSWER", r["error"]); continue
    m = sum(r["missing"].values(), [])
    print("CHAT |", r["model"], r["prompt"], r["chat"], "| kept", 13 - len(m), "of 13 | missing", m, "| other missing", r["missing_other"], "| new", r["not_in_update"], "|", r["words"], "words")
print()
for _, m in MODELS:
    for k in ("plain", "keep", "unchecked"):
        g = [r for r in R if r["model"] == m and r["prompt"] == k and r["answer"]]
        full = sum(not sum(r["missing"].values(), []) for r in g)
        print("TOTAL |", m, "|", k, "| answers", len(g), "| all 13 kept in", full, "| times", sum(not r["missing"]["times"] for r in g), "pods", sum(not r["missing"]["pods"] for r in g), "codes", sum(not r["missing"]["codes"] for r in g), "| all 5 others in", sum(not r["missing_other"] for r in g))
