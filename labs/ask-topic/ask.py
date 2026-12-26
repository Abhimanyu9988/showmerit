import json, os, re, urllib.request
P = open("prompt.txt").read()
def post(u, b, h):
    r = urllib.request.Request(u, json.dumps(b).encode() if b else None, {"content-type": "application/json", **h})
    return json.load(urllib.request.urlopen(r, timeout=180))
ver = lambda i: tuple(int(x) for x in re.findall(r"\d+", i))
def gpt():
    h = {"authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}
    m = max((x["id"] for x in post("https://api.openai.com/v1/models", None, h)["data"] if re.fullmatch(r"gpt-\d+(?:\.\d+)?", x["id"])), key=ver)
    d = post("https://api.openai.com/v1/responses", {"model": m, "input": P}, h)
    return m, "".join(c.get("text", "") for o in d["output"] for c in (o.get("content") or []) if c.get("type") == "output_text")
def gem():
    h = {"x-goog-api-key": os.environ["GEMINI_LAB_API_KEY"]}; b = "https://generativelanguage.googleapis.com/v1beta/"
    ms = [x["name"] for x in post(b + "models?pageSize=1000", None, h)["models"] if re.fullmatch(r"models/gemini-[\d.]+-pro(-preview)?", x["name"])]
    m = max(ms, key=ver)
    d = post(b + m + ":generateContent", {"contents": [{"parts": [{"text": P}]}]}, h)
    return m, "".join(p.get("text", "") for p in d["candidates"][0]["content"]["parts"])
for f in (gpt, gem):
    try: m, t = f()
    except Exception as e: m, t = f.__name__, "NO ANSWER " + str(e) + " " + (e.read()[:300].decode() if hasattr(e, "read") else "")
    for l in t.strip().split("\n"): print("ANSWER |", m, "|", l)
