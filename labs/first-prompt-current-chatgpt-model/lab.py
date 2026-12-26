import json, os, re, urllib.request
H = {"content-type": "application/json", "authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}
for m in ("gpt-6-luna", "gpt-6-sol"):
    for k in ("vague", "clear"):
        r = []
        for n in range(5):
            try: d = json.load(urllib.request.urlopen(urllib.request.Request("https://api.openai.com/v1/responses", json.dumps({"model": m, "input": open(k + ".txt").read()}).encode(), H), timeout=180))
            except Exception as e: print("LAB |", m, k, "NO ANSWER", e); continue
            a = "".join(c.get("text", "") for o in d["output"] for c in (o.get("content") or []) if c.get("type") == "output_text"); t = a.lower()
            b = len(re.findall(r"\[[^\]]+\]", a)); r.append((b, bool("wednesday" in t and re.search(r"14:00|\b2(:00)?\s?p\.?m", t) and "thursday" in t and re.search(r"11:00|\b11\s?a\.?m", t))))
            print("LAB |", d["model"], k, n + 1, "| blanks", b, "|", a.replace("\n", " / ")[:260])
        print("VERDICT |", m, k, "| blanks per answer", [x[0] for x in r], "| both times", sum(x[1] for x in r), "of", len(r))
