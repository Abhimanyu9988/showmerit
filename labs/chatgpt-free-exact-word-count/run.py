#!/usr/bin/env python3
"""Can the model behind ChatGPT's free plan write a message of exactly N words? With thinking off, and with its normal thinking.

Free and Go use GPT-6 Luna, GPT-6.3 Astra starts on Plus (OpenAI's own pages, read 20 and 22 Dec 2026). We ask through
OpenAI's developer service, not the ChatGPT app, because there thinking can be switched off for sure. The app adds its
own instructions, so this compares settings of a model, not the plans.
A word is what stands between two spaces, as in most word counters. alt_words counts "well-earned" as two and ignores a lone dash.
"""
import concurrent.futures as cf, datetime as dt, json, os, pathlib, re, sys, time, urllib.error, urllib.request
OUT = pathlib.Path(sys.argv[1]); MOCK = bool(os.environ.get("MOCK")); KEY = os.environ.get("OPENAI_LAB_API_KEY", "")
CONFIGS = [("luna-off", "gpt-6-luna", "none", 8), ("luna-thinking", "gpt-6-luna", None, 8), ("astra", "gpt-6.3-astra", None, 2)]
PRICE = {"gpt-6-luna": (.10, .50), "gpt-6.3-astra": (8.0, 40.0)}   # $ per 1M tokens, developers.openai.com, 20 Dec 2026
JOBS = {
    "birthday": (40, "Write a birthday message for my coworker Sam."),
    "thanks": (30, "Write a thank-you note to my neighbour who watered my plants while I was away."),
    "away": (25, "Write an out-of-office reply. I'm back on 4 January."),
    "invite": (50, "Write an invitation to a small dinner at my place on Saturday at 7."),
    "caption": (20, "Write a caption for a photo of my dog in the snow."),
}
def prompt(n, ask): return f"{ask} It must be exactly {n} words long. Reply with only the text."
def count(t): return len(t.split())
def alt(t): return len(re.findall(r"[^\W_]+(?:['’.][^\W_]+)*", t))
def call(model, effort, p):
    body = {"model": model, "input": p, "max_output_tokens": 12000}
    if effort: body["reasoning"] = {"effort": effort}
    for n in range(1, 6):
        try:
            q = urllib.request.Request("https://api.openai.com/v1/responses", data=json.dumps(body).encode(), headers={"authorization": f"Bearer {KEY}", "content-type": "application/json"})
            with urllib.request.urlopen(q, timeout=600) as r: return json.load(r)
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and n < 5: time.sleep(12 * n); continue
            return {"error": f"HTTP {e.code}: {e.read()[:300].decode(errors='replace')}"}
        except (urllib.error.URLError, TimeoutError) as e:
            if n < 5: time.sleep(12 * n); continue
            return {"error": str(e)}
def one(a):
    label, model, effort, job, t = a; n, ask = JOBS[job]; t0 = time.time()
    r = {"model": model, "status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": " ".join(["word"] * n)}]}], "usage": {}} if MOCK else call(model, effort, prompt(n, ask))
    text = "" if r.get("error") else "".join(c.get("text", "") for o in r.get("output", []) if o.get("type") == "message" for c in o.get("content", []))
    bad = bool(r.get("error")) or r.get("status") != "completed" or not text.strip()
    (OUT / "answers" / f"{label}__{job}__{t}.txt").write_text(text or str(r.get("error") or r.get("status")))
    u = r.get("usage") or {}; pi, po = PRICE[model]; i, o = u.get("input_tokens", 0), u.get("output_tokens", 0)
    return dict(config=label, served=r.get("model") or model, effort=(r.get("reasoning") or {}).get("effort") or effort or "default", job=job, attempt=t, asked=n, words="" if bad else count(text), alt_words="" if bad else alt(text), exact="NO ANSWER" if bad else count(text) == n, output_tokens=o, cost_usd=round((i * pi + o * po) / 1e6, 6), seconds=round(time.time() - t0, 1))
(OUT / "answers").mkdir(parents=True, exist_ok=True)
(OUT / "prompts.json").write_text(json.dumps({k: prompt(*v) for k, v in JOBS.items()}, indent=1))
print("start", dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), "mock" if MOCK else "", "run", os.environ.get("GITHUB_RUN_ID", "local"))
todo = [(l, m, e, j, t) for l, m, e, k in CONFIGS for j in JOBS for t in range(1, k + 1)]
with cf.ThreadPoolExecutor(6) as ex: rows = list(ex.map(one, todo))
(OUT / "results.tsv").write_text("\t".join(rows[0]) + "\n" + "".join("\t".join(str(v) for v in r.values()) + "\n" for r in rows))
S = []
for l, *_ in CONFIGS:
    q = [r for r in rows if r["config"] == l]
    S.append(f"{l:14} exact {sum(r['exact'] is True for r in q)}/{len(q)}  no answer {sum(r['exact'] == 'NO ANSWER' for r in q)}  cost ${sum(r['cost_usd'] for r in q):.4f}  average {sum(r['seconds'] for r in q) / len(q):.1f} s  effort {q[0]['effort']}  served {q[0]['served']}")
    for j in JOBS: S.append(f"  {j:9} asked {JOBS[j][0]}: " + " ".join(str(r["words"]) for r in q if r["job"] == j) + "   | hyphens split: " + " ".join(str(r["alt_words"]) for r in q if r["job"] == j))
(OUT / "summary.txt").write_text("\n".join(S) + "\n"); print("\n".join(S))
if any(r["exact"] == "NO ANSWER" for r in rows): sys.exit("some calls gave no answer: not a result")
