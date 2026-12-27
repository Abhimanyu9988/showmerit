import json, os, urllib.error, pathlib, sys, urllib.request

out = sys.argv[1]
who = [4, 5] if out.rstrip("/").endswith("run2") else [1, 2, 3]
ASK = ("Below is a short text by an unknown author. How likely is it that an AI wrote it? Reply with only JSON: "
       '{"chance_ai": <0 to 100>, "sentence": "<the one sentence that gives it away most, or empty>", "why": "<under 20 words>"}\n\nTEXT:\n')
for f in sorted(pathlib.Path("texts").glob("*.txt")):
    for n in who:
        body = {"model": "claude-sonnet-5-6", "max_tokens": 1500, "messages": [{"role": "user", "content": ASK + f.read_text()}]}
        r = urllib.request.Request("https://api.anthropic.com/v1/messages", json.dumps(body).encode(),
                                   {"content-type": "application/json", "anthropic-version": "2023-06-01", "x-api-key": os.environ["CLAUDE_LAB_API_KEY"]})
        try:
            d = json.load(urllib.request.urlopen(r, timeout=120))
            a = " ".join(c.get("text", "") for c in d["content"] if c.get("type") == "text")
        except urllib.error.HTTPError as e:
            a = f"NO ANSWER {e.code} {e.read()[:200]!r}"
        line = f"READER {n} | {f.stem} | {' '.join(a.split())}"
        print(line)
        open(out + "/scores.txt", "a").write(line + "\n")
