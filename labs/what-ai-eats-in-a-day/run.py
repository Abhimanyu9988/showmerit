#!/usr/bin/env python3
"""What does one person's day of questions cost the AI? Ten everyday questions to the model behind ChatGPT's free plan,
each in a fresh chat and then all ten in one long chat. Counts requests, tokens, time and list-price cost, and records
when every piece of the answer arrives (streaming).

Asked through OpenAI's developer service, not the ChatGPT app: the app adds its own instructions and may shorten old
messages, so its numbers differ. Electricity isn't measured here; nobody outside OpenAI can.
"""
import datetime as dt, json, os, pathlib, sys, time, urllib.error, urllib.request
OUT = pathlib.Path(sys.argv[1]); MOCK = bool(os.environ.get("MOCK")); KEY = os.environ.get("OPENAI_LAB_API_KEY", "")
MODEL = "gpt-6-luna"; PI, PC, PO = .10, .01, .50   # $ per 1M tokens: input, cached input, output (read 1 Jan 2027)
Q = ["Why is the sky blue?", "What can I cook with eggs, rice and spinach?", "Write a short text to my boss: I'm running 15 minutes late.",
     "How long should I boil an egg?", "What's a good gift for my dad? He likes gardening.", "Explain inflation to me like I'm ten.",
     "How do I get a coffee stain out of a white shirt?", "Give me a 20-minute workout without equipment.",
     "What should I see in Lisbon in two days?", "Tell me a short bedtime story about a fox."]
def stream(msgs):
    if MOCK:
        n = sum(len(m["content"]) for m in msgs) // 4
        return "blue light scatters", [[.3, "blue "], [.35, "light "], [.4, "scatters"]], {"input_tokens": n, "output_tokens": 3}, MODEL, .45
    body = {"model": MODEL, "input": msgs, "stream": True, "store": False, "max_output_tokens": 4000, "reasoning": {"effort": "none"}}
    for n in range(1, 6):
        t0 = time.time(); ev = []; done = None
        try:
            r = urllib.request.Request("https://api.openai.com/v1/responses", data=json.dumps(body).encode(), headers={"authorization": f"Bearer {KEY}", "content-type": "application/json"})
            with urllib.request.urlopen(r, timeout=300) as s:
                for line in s:
                    if not line.startswith(b"data: {"): continue
                    d = json.loads(line[6:])
                    if d["type"] == "response.output_text.delta": ev.append([round(time.time() - t0, 3), d["delta"]])
                    elif d["type"] in ("response.completed", "response.incomplete", "response.failed"): done = d["response"]
            if not done or done["status"] != "completed": sys.exit(f"not completed: {done and done.get('status')}")
            return "".join(e[1] for e in ev), ev, done["usage"], done["model"], round(time.time() - t0, 2)
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and n < 5: time.sleep(10 * n); continue
            sys.exit(f"HTTP {e.code}: {e.read()[:300].decode(errors='replace')}")
(OUT / "answers").mkdir(parents=True, exist_ok=True)
print("start", dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), "mock" if MOCK else "", "run", os.environ.get("GITHUB_RUN_ID", "local"))
rows = []
for way in ("fresh", "one-chat"):
    hist = []
    for i, q in enumerate(Q, 1):
        msgs = (hist if way == "one-chat" else []) + [{"role": "user", "content": q}]
        text, ev, u, served, secs = stream(msgs)
        hist = msgs + [{"role": "assistant", "content": text}]
        inp, out = u["input_tokens"], u["output_tokens"]; c = (u.get("input_tokens_details") or {}).get("cached_tokens", 0)
        rows.append(dict(way=way, n=i, served=served, input_tokens=inp, cached=c, output_tokens=out, words=len(text.split()), pieces=len(ev),
                         first_piece_s=ev[0][0], seconds=secs, cost_usd=round(((inp - c) * PI + c * PC + out * PO) / 1e6, 8)))
        (OUT / "answers" / f"{way}-{i:02}.json").write_text(json.dumps({"question": q, "answer": text, "pieces": ev, "usage": u}, ensure_ascii=False, indent=0))
(OUT / "results.tsv").write_text("\t".join(rows[0]) + "\n" + "".join("\t".join(map(str, r.values())) + "\n" for r in rows))
S = []
for w in ("fresh", "one-chat"):
    r = [x for x in rows if x["way"] == w]; t = lambda k: sum(x[k] for x in r)
    S.append(f"{w:9} requests {len(r)}  input {t('input_tokens')} (cached {t('cached')})  output {t('output_tokens')}  words {t('words')}  seconds {t('seconds'):.1f}  cost ${t('cost_usd'):.6f}")
    S += [f"   {x['n']:2} in {x['input_tokens']:5} out {x['output_tokens']:5} pieces {x['pieces']:5} first {x['first_piece_s']:.2f}s total {x['seconds']:.2f}s" for x in r]
(OUT / "summary.txt").write_text("\n".join(S) + "\n"); print("\n".join(S))
