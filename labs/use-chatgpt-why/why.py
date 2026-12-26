import json, os, re, urllib.request, urllib.error
H = {"content-type": "application/json", "authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}
def post(u, b=None): return json.load(urllib.request.urlopen(urllib.request.Request("https://api.openai.com/v1/" + u, json.dumps(b).encode() if b else None, H), timeout=240))
ids = sorted(x["id"] for x in post("models")["data"]); chat = [i for i in ids if re.match(r"(gpt-[5-9]|chatgpt|o\d)", i) and not re.search(r"audio|image|realtime|transcribe|tts|search|codex", i)]
print("LAB | models", ", ".join(chat))
P = open("meeting.txt").read().strip(); Q = P.replace("Reply with only the start and end time, 24-hour clock.", "End with the start and end time, 24-hour clock.")
def run(tag, m, p, **k):
    for n in range(3):
        try:
            d = post("responses", {"model": m, "input": p, **k}); t = "".join(c.get("text", "") for o in d["output"] for c in (o.get("content") or []) if c.get("type") == "output_text")
            print("LAB |", tag, "|", d.get("model"), "| effort", (d.get("reasoning") or {}).get("effort"), "| thinking tokens", d["usage"].get("output_tokens_details", {}).get("reasoning_tokens"), "|", t.replace("\n", " / ")[-160:])
        except urllib.error.HTTPError as e: print("LAB |", tag, m, "| ERROR", e.code, e.read()[:200]); break
run("as in the lab", "gpt-5.5", P)
run("effort medium", "gpt-5.5", P, reasoning={"effort": "medium"})
run("may explain first", "gpt-5.5", Q)
for m in [i for i in chat if re.search(r"astra|chat-latest|gpt-[6-9]", i) and not re.search(r"\d{4}-\d\d", i)][:5]: run("other model", m, P)
