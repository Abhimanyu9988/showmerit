import json, os, re, urllib.request
H = {"content-type": "application/json", "authorization": "Bearer " + os.environ["OPENAI_LAB_API_KEY"]}
def call(path, body=None):
    r = urllib.request.Request("https://api.openai.com/v1/" + path, json.dumps(body).encode() if body else None, H)
    return json.load(urllib.request.urlopen(r, timeout=180))
ids = [m["id"] for m in call("models")["data"] if re.fullmatch(r"gpt-\d+(?:\.\d+)?", m["id"])]
model = max(ids, key=lambda i: tuple(int(x) for x in re.findall(r"\d+", i)))
d = call("responses", {"model": model, "input": open("prompt.txt").read()})
t = " ".join(c.get("text", "") for o in d["output"] for c in (o.get("content") or []) if c.get("type") == "output_text")
print("READER 0 |", model, "|", " // ".join(t.split("\n")))
