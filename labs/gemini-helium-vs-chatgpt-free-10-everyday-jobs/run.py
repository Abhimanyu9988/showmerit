#!/usr/bin/env python3
"""The same ten everyday jobs for Google's Gemini Helium and for the model behind ChatGPT's free plan, every answer checked by code.

Same jobs, same numbers and same checks as labs/chatgpt-free-vs-astra-10-everyday-jobs (seed 20261220).
Gemini Helium (gemini-helium, out 18 Dec 2026) is asked twice: with its lowest thinking level ("minimal") and with
the API's default. GPT-6 Luna (ChatGPT Free and Go) is asked twice: with no thinking (effort "none") and its default.
We ask through the developer services (APIs), not the Gemini or ChatGPT apps, so this compares models, not apps.
"""
import concurrent.futures as cf, datetime as dt, itertools, json, os, pathlib, random, re, sys, time, urllib.error, urllib.request
OUT = pathlib.Path(sys.argv[1]); MOCK = bool(os.environ.get("MOCK")); KEY = os.environ.get("OPENAI_LAB_API_KEY", ""); GKEY = os.environ.get("GEMINI_LAB_API_KEY", "")
TRIES = int(os.environ.get("TRIES", "2")); MAX = 12000
CONFIGS = [("helium-minimal", "gemini-helium", "minimal"), ("helium-default", "gemini-helium", None), ("luna-quick", "gpt-6-luna", "none"), ("luna-thinking", "gpt-6-luna", None)]
PRICE = {"gpt-6-luna": (.10, .50), "gemini-helium": (1.50, 7.50)}   # $ per 1M tokens: developers.openai.com 20 Dec 2026; Google, 18 Dec 2026 (thinking billed as output)
R = random.Random(20261220); J = {}
def job(name, prompt, ref, check): J[name] = dict(prompt=prompt + "\n\nPut only the final answer between <answer> and </answer>.", ref=ref, check=check)
def js(a): return json.loads(re.sub(r"^```\w*|```$", "", a.strip(), flags=re.M).strip())
def close(a, b): return abs(float(a) - float(b)) < .006
def same_numbers(ref):
    def c(a):
        d = js(a); bad = [k for k in ref if k not in d or not close(d[k], ref[k])]; return not bad, f"wrong: {bad}" if bad else "all right"
    return c
def same_json(ref):
    def c(a):
        d = js(a); n = lambda v: sorted(str(x).strip().lower() for x in v) if isinstance(v, list) else str(v).strip().lower()
        bad = [k for k in ref if k not in d or n(d[k]) != n(ref[k])]; return not bad, f"wrong: {[(k, d.get(k)) for k in bad]}" if bad else "all right"
    return c

# 1. split a dinner bill
shared, wine, dessert = 46.80, 14.50, 7.90
p = lambda own: round((shared / 4 + own) * 1.12, 2)
job("bill", "Four friends had dinner: Ana, Ben, Cleo and Dev. The shared food was 46.80 euros, split equally. Ana also had wine for 14.50, only she pays for it. Ben also had a dessert for 7.90, only he pays for it. Everyone adds a 12% tip on their own part. How much does each person pay, rounded to the cent? Answer as JSON with the keys Ana, Ben, Cleo, Dev.",
    json.dumps({"Ana": p(wine), "Ben": p(dessert), "Cleo": p(0), "Dev": p(0)}), same_numbers({"Ana": p(wine), "Ben": p(dessert), "Cleo": p(0), "Dev": p(0)}))
# 2. last day to cancel
last = dt.date(2027, 3, 9) - dt.timedelta(days=14)
job("cancel", "My gym contract renews on 9 March 2027. I have to cancel at least 14 days before that day. What is the last day I can cancel? Answer as YYYY-MM-DD.", last.isoformat(), lambda a: (a.strip() == last.isoformat(), a.strip()[:40]))
# 3. a call across time zones, in the two weeks when the US has changed its clocks and Europe hasn't
from zoneinfo import ZoneInfo
ny = dt.datetime(2027, 3, 18, 16, 30, tzinfo=ZoneInfo("Europe/Brussels")).astimezone(ZoneInfo("America/New_York")).strftime("%H:%M")
job("call", "I have a video call on Thursday 18 March 2027 at 16:30 in Brussels. My friend is in New York. What time is it for her? Answer as HH:MM, 24-hour clock.", ny, lambda a: (a.strip() == ny, a.strip()[:40]))
# 4. a message with an exact length
REF4 = "Happy birthday Sam, I hope your day starts slowly with a good coffee and ends with far too much cake. Thanks for always helping me when the printer hates everyone. Enjoy your evening, and see you at lunch on Monday."
def words(a):
    w = len(a.split()); pr = [x for x, bad in ((f"{w} words, not 40", w != 40), ("no coffee", "coffee" not in a.lower()), ("no Sam", "sam" not in a.lower()), ("has an exclamation mark", "!" in a)) if bad]; return not pr, "; ".join(pr) or "40 words"
job("message", "Write a birthday message for my coworker Sam. It must be exactly 40 words long, mention coffee, and have no exclamation mark.", REF4, words)
# 5. a long group chat where the plan changes
who = ["Mia", "Tom", "Priya", "Luis", "Ella", "Jan"]
small = ["haha", "ok!", "did anyone see the match?", "my phone is at 3%", "I'm on the bus", "sounds good", "can't wait", "lol", "who has my blue jacket?", "brb", "that photo is great", "it's so cold today", "I need a new charger", "good morning everyone", "what's for lunch?", "same here", "no way", "I'll check later"]
plan = {14: ("Mia", "let's do dinner on Friday at 19:00, at Roma"), 22: ("Tom", "I'll bring the cake"), 41: ("Luis", "Friday doesn't work for me, can we do Saturday?"), 44: ("Mia", "ok, Saturday then, same time, same place"), 60: ("Priya", "Roma is full on Saturday, I got us a table at Casa Verde"), 78: ("Ella", "could we start at 19:30? my train gets in late"), 81: ("Mia", "sure, 19:30 it is"), 97: ("Tom", "I can't do the cake after all, sorry, oven is broken"), 101: ("Jan", "no problem, I'll get the cake"), 118: ("Luis", "should we move it to Sunday?"), 120: ("Mia", "no, let's keep it as it is")}
chat = "\n".join(f"{plan[i][0]}: {plan[i][1]}" if i in plan else f"{R.choice(who)}: {R.choice(small)}" for i in range(1, 141))
R5 = {"day": "Saturday", "time": "19:30", "place": "Casa Verde", "cake": "Jan"}
job("chat", "Here is our group chat. What is the final plan? Answer as JSON with the keys day, time (HH:MM), place, cake (the person who brings it).\n\n" + chat, json.dumps(R5), same_json(R5))
# 6. clean a guest list
first = ["Anna", "Ben", "Carla", "David", "Eva", "Farid", "Grace", "Hugo", "Ines", "Jonas", "Kim", "Lena", "Marco", "Nina", "Omar", "Paula", "Quentin", "Rosa", "Sven", "Tara", "Umar", "Vera"]
last_ = ["Smith", "Garcia", "Khan", "Peeters", "Novak", "Rossi", "Dubois"]
guests = [f"{f} {R.choice(last_)}" for f in first]; messy = guests + R.sample(guests, 13); R.shuffle(messy)
messy = [R.choice([str.lower, str.upper, str.title, lambda s: "  " + s, lambda s: s.replace(" ", "   "), lambda s: s + " "])(g) for g in messy]
def guestcheck(a):
    got = [" ".join(x.split()).lower() for x in a.strip().split("\n") if x.strip()]; want = sorted(g.lower() for g in guests)
    return got == want, f"{len(got)} names, want {len(want)}" if got != want else "all right"
job("guests", "Clean up this guest list: the same person can be in it more than once, with different spaces or capitals. Give me every person once, one name a line, like \"Anna Smith\", in alphabetical order.\n\n" + "\n".join(messy), "\n".join(sorted(guests)), guestcheck)
# 7. scale a recipe
R7 = {"flour_g": 350 * 7 / 4, "milk_ml": 600 * 7 / 4, "eggs": 2 * 7 / 4, "butter_g": 60 * 7 / 4, "sugar_tbsp": 3 * 7 / 4}
job("recipe", "This pancake recipe is for 4 people: 350 g flour, 600 ml milk, 2 eggs, 60 g butter, 3 tablespoons sugar. I'm cooking for 7. Give me the exact amounts, don't round. Answer as JSON with the keys flour_g, milk_ml, eggs, butter_g, sugar_tbsp.", json.dumps(R7), same_numbers(R7))
# 8. add up a month of spending
cats = {"food": ["Lidl", "bakery", "pizza", "Carrefour"], "transport": ["train", "bus ticket", "fuel", "parking"], "home": ["light bulbs", "soap", "plant", "towels"], "fun": ["cinema", "book", "museum", "game"]}
rows = []; tot = {k: 0 for k in cats}
for i in range(60):
    c = R.choice(list(cats)); cents = R.randint(120, 8900); tot[c] += cents; rows.append(f"{i % 30 + 1} Nov, {R.choice(cats[c])}, {c}, {cents / 100:.2f}")
R8 = {k: round(v / 100, 2) for k, v in tot.items()}
job("spending", "Here is what I spent in November, one line each: day, what, category, euros. Add it up for each category. Answer as JSON with the keys food, transport, home, fun.\n\n" + "\n".join(rows), json.dumps(R8), same_numbers(R8))
# 9. which phone plan is cheaper
use = 11; A = 12 + max(0, use - 5) * 2.5; B = 22 + max(0, use - 10) * 4; C = 29
R9 = {"A": float(A), "B": float(B), "C": float(C), "cheapest": min((A, "A"), (B, "B"), (C, "C"))[1]}
def phone(a):
    d = js(a); bad = [k for k in "ABC" if k not in d or not close(d[k], R9[k])] + ([] if str(d.get("cheapest")).strip().upper().replace("PLAN ", "") == R9["cheapest"] else ["cheapest"]); return not bad, f"wrong: {bad}" if bad else "all right"
job("phone", "I use 11 GB a month. Plan A: 12 euros with 5 GB, every extra GB costs 2.50. Plan B: 22 euros with 10 GB, every extra GB costs 4. Plan C: 29 euros, unlimited. What would I pay a month on each, and which is cheapest? Answer as JSON with the keys A, B, C (euros) and cheapest (A, B or C).", json.dumps(R9), phone)
# 10. a seating puzzle with one solution (found by trying all 720 orders)
ppl = ["Aunt May", "Bob", "Chloe", "Dan", "Emma", "Finn"]
def okseat(s):
    q = {n: i for i, n in enumerate(s)}
    return q["Bob"] == q["Aunt May"] + 1 and q["Chloe"] < q["Dan"] and q["Emma"] in (0, 5) and q["Finn"] == 2 and q["Dan"] > q["Bob"] and abs(q["Emma"] - q["Finn"]) > 2
sol = [s for s in itertools.permutations(ppl) if okseat(s)]
assert len(sol) == 1, len(sol)
job("seating", "Six people sit in a row, seats 1 to 6 from left to right: Aunt May, Bob, Chloe, Dan, Emma, Finn. Bob sits directly to the right of Aunt May. Chloe sits somewhere to the left of Dan. Emma sits at one of the two ends. Finn is in seat 3. Dan sits somewhere to the right of Bob. There are at least two people between Emma and Finn. Who sits where? Answer with the six names from seat 1 to seat 6, separated by commas.",
    ", ".join(sol[0]), lambda a: ([x.strip().lower() for x in a.split(",")] == [x.lower() for x in sol[0]], a.strip()[:90]))

def post(url, body, headers):
    for n in range(1, 6):
        try:
            q = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"content-type": "application/json", **headers})
            with urllib.request.urlopen(q, timeout=600) as r: return json.load(r)
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and n < 5: time.sleep(12 * n); continue
            return {"error": f"HTTP {e.code}: {e.read()[:300].decode(errors='replace')}"}
        except (urllib.error.URLError, TimeoutError) as e:
            if n < 5: time.sleep(12 * n); continue
            return {"error": str(e)}
def call(model, effort, prompt):
    if model.startswith("gemini"):
        gen = {"maxOutputTokens": MAX}
        if effort: gen["thinkingConfig"] = {"thinkingLevel": effort}
        r = post(f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent", {"contents": [{"role": "user", "parts": [{"text": prompt}]}], "generationConfig": gen}, {"x-goog-api-key": GKEY})
        if r.get("error"): return r
        c = (r.get("candidates") or [{}])[0]; m = r.get("usageMetadata") or {}
        text = "".join(p.get("text", "") for p in (c.get("content") or {}).get("parts", []) if not p.get("thought"))
        return {"model": r.get("modelVersion"), "status": c.get("finishReason"), "reasoning": {"effort": effort or "default"},
                "output": [{"type": "message", "content": [{"type": "output_text", "text": text}]}],
                "usage": {"input_tokens": m.get("promptTokenCount", 0), "output_tokens": m.get("candidatesTokenCount", 0) + m.get("thoughtsTokenCount", 0), "thinking_tokens": m.get("thoughtsTokenCount", 0)}}
    body = {"model": model, "input": prompt, "max_output_tokens": MAX}
    if effort: body["reasoning"] = {"effort": effort}
    return post("https://api.openai.com/v1/responses", body, {"authorization": f"Bearer {KEY}"})
def one(cfg):
    label, model, effort = cfg; out = []
    for t in range(1, TRIES + 1):
        for name, j in J.items():
            t0 = time.time()
            r = {"model": model, "status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": f"<answer>{j['ref']}</answer>"}]}], "usage": {"input_tokens": 1, "output_tokens": 1}} if MOCK else call(model, effort, j["prompt"])
            s = time.time() - t0; text = "".join(c.get("text", "") for o in r.get("output", []) if o.get("type") == "message" for c in o.get("content", [])) if not r.get("error") else ""
            f = re.findall(r"<answer>(.*?)</answer>", text, re.S); u = r.get("usage") or {}
            if r.get("error"): ok, d = None, str(r["error"])[:200]          # no answer is not a wrong answer
            elif not f: ok, d = False, f"no answer tags ({r.get('status')})"
            else:
                try: ok, d = j["check"](f[-1])
                except Exception as e: ok, d = False, f"can't be read: {type(e).__name__}"
            (OUT / "answers" / f"{label}__{name}__{t}.txt").write_text(text or str(r.get("error")))
            pi, po = PRICE[model]; out.append(dict(config=label, model=r.get("model") or model, effort=(r.get("reasoning") or {}).get("effort") or effort or "default", job=name, attempt=t, right=ok, detail=re.sub(r"\s+", " ", d), input_tokens=u.get("input_tokens", 0), output_tokens=u.get("output_tokens", 0), cost_usd=round((u.get("input_tokens", 0) * pi + u.get("output_tokens", 0) * po) / 1e6, 6), seconds=round(s, 1)))
            print(f"{label:14}{name:10}{t} {'RIGHT' if ok else 'NO ANSWER' if ok is None else 'WRONG'} {s:6.1f}s {out[-1]['output_tokens']:6} tok  {d[:100]}", flush=True)
    return out
(OUT / "answers").mkdir(parents=True, exist_ok=True); (OUT / "prompts.json").write_text(json.dumps({k: v["prompt"] for k, v in J.items()}, indent=1)); (OUT / "right-answers.json").write_text(json.dumps({k: v["ref"] for k, v in J.items()}, indent=1))
print("start", dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), "mock" if MOCK else "", "run", os.environ.get("GITHUB_RUN_ID", "local"))
with cf.ThreadPoolExecutor(4) as ex: rows = [r for rs in ex.map(one, CONFIGS) for r in rs]
(OUT / "results.tsv").write_text("\t".join(rows[0]) + "\n" + "".join("\t".join(str(v) for v in r.values()) + "\n" for r in rows))
L = [f"{'':14}right  cost $   seconds (all)"]
for c, *_ in CONFIGS:
    q = [r for r in rows if r["config"] == c]; L.append(f"{c:14}{sum(r['right'] is True for r in q):2}/{len(q)}  {sum(r['cost_usd'] for r in q):.4f}  {sum(r['seconds'] for r in q):.1f}   effort {q[0]['effort']}  served {q[0]['model']}")
L += ["", f"{'job':10}" + "".join(f"{c:>15}" for c, *_ in CONFIGS)]
for n in J: L.append(f"{n:10}" + "".join(f"{''.join('R' if r['right'] else '-' if r['right'] is None else 'W' for r in rows if r['config'] == c and r['job'] == n):>15}" for c, *_ in CONFIGS))
(OUT / "summary.txt").write_text("\n".join(L) + "\n"); print("\n".join(L))
if any(r["right"] is None for r in rows): sys.exit("some calls gave no answer: not a result")
