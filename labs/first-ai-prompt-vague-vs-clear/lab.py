import json, os, re, sys, urllib.request
OUT = sys.argv[1]
def post(u, b, h):
    r = urllib.request.Request(u, json.dumps(b).encode() if b else None, {"content-type": "application/json", **h})
    return json.load(urllib.request.urlopen(r, timeout=180))
ver = lambda i: tuple(int(x) for x in re.findall(r"\d+", i))
OH = {"authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}
GH = {"x-goog-api-key": os.environ["GEMINI_LAB_API_KEY"]}; GB = "https://generativelanguage.googleapis.com/v1beta/"
def gpt(p):
    d = post("https://api.openai.com/v1/responses", {"model": GM, "input": p}, OH)
    return "".join(c.get("text", "") for o in d["output"] for c in (o.get("content") or []) if c.get("type") == "output_text")
def gem(p):
    d = post(GB + EM + ":generateContent", {"contents": [{"parts": [{"text": p}]}]}, GH)
    return "".join(x.get("text", "") for x in d["candidates"][0]["content"]["parts"])
GM = max((x["id"] for x in post("https://api.openai.com/v1/models", None, OH)["data"] if re.fullmatch(r"gpt-\d+(?:\.\d+)?", x["id"])), key=ver)
EM = max((x["name"] for x in post(GB + "models?pageSize=1000", None, GH)["models"] if re.fullmatch(r"models/gemini-[\d.]+-pro(-preview)?", x["name"])), key=ver)
rows = []
for name, model, ask in (("openai", GM, gpt), ("google", EM, gem)):
    for kind in ("vague", "clear"):
        p = open(kind + ".txt").read()
        for n in range(1, 6):
            try: a = ask(p)
            except Exception as e: a = None; print("LAB |", model, kind, n, "| NO ANSWER", e); rows.append((model, kind, n, None)); continue
            blanks = re.findall(r"\[[^\]]+\]", a)
            t = a.lower()
            wed = "wednesday" in t and re.search(r"14:00|\b2(:00)?\s?p\.?m", t); thu = "thursday" in t and re.search(r"11:00|\b11\s?a\.?m", t)
            ok = not blanks and bool(wed) and bool(thu)
            rows.append((model, kind, n, ok))
            print("LAB |", model, "|", kind, n, "| ready", ok, "| blanks", len(blanks), "| words", len(a.split()), "|", a.replace("\n", " / "))
            open(f"{OUT}/{name}-{kind}-{n}.txt", "w").write(a)
for m in (GM, EM):
    for k in ("vague", "clear"):
        r = [x[3] for x in rows if x[0] == m and x[1] == k]
        print("VERDICT |", m, "|", k, "| ready to send", sum(bool(x) for x in r), "of", len(r), "| no answer", r.count(None))
