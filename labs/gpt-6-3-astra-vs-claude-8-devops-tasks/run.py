"""Ask GPT-6.3 Astra and four Claude models the same 8 DevOps tasks and check every answer with code.

The tasks, prompts and checks are the ones of labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks, unchanged.

Input:  CLAUDE_LAB_API_KEY and OPENAI_LAB_API_KEY in the environment (or MOCK=1), the output folder as argv[1].
Output: models.json, prompts.json, results.tsv, summary.txt and answers/<model>__<task>.txt in that folder.
Rules:  no model grades an answer; every check below is code. Model-written code (the Python fix) runs in a
        subprocess with an empty environment and a 10 s timeout, so it can't see the keys. The keys are never printed.
Prices: Claude list prices from https://platform.claude.com/docs/en/about-claude/pricing, read 9 Dec 2026; GPT-6.3 Astra
        $8 in, $40 out per million tokens (19 Dec 2026). Read both pages again on the day the result is published.
"""
import concurrent.futures as cf
import datetime as dt
import ipaddress
import json
import os
import pathlib
import platform
import random
import re
import statistics
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

import yaml

OUT = pathlib.Path(sys.argv[1])
MOCK = bool(os.environ.get("MOCK"))
KEY = os.environ.get("CLAUDE_LAB_API_KEY", "")
OPENAI_KEY = os.environ.get("OPENAI_LAB_API_KEY", "")
API = "https://api.anthropic.com/v1"
OPENAI_API = "https://api.openai.com/v1"
MODELS = ["gpt-6.3-astra", "claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
SHORT = {"gpt-6.3-astra": "astra", "claude-fable-5-2": "fable", "claude-opus-5-5": "opus", "claude-sonnet-5-5": "sonnet", "claude-haiku-5-5": "haiku"}
# USD per million tokens: input, output (standard tier; every prompt here is far below the long-context tier)
PRICE = {"gpt-6.3-astra": (8.0, 40.0), "claude-fable-5-2": (8.0, 40.0), "claude-opus-5-5": (4.0, 20.0),
         "claude-sonnet-5-5": (2.0, 10.0), "claude-haiku-5-5": (0.10, 0.50)}
MAX_TOKENS = 16000
FORMAT = "\n\nPut only your final answer inside <answer></answer> tags, with nothing else inside them."

# ---------- the 8 tasks: prompt, reference answer (for MOCK only) and a code check ----------
TASKS = {}


def task(name, prompt, reference):
    def wrap(check):
        TASKS[name] = {"prompt": prompt + FORMAT, "reference": reference, "check": check}
        return check
    return wrap


def as_json(ans):
    ans = ans.strip()
    ans = re.sub(r"^```(?:json)?\s*|\s*```$", "", ans)
    return json.loads(ans)


# 1. CIDR overlap and AWS usable addresses
CIDRS = ["10.20.96.0/19", "10.20.128.0/20", "10.20.160.0/21", "10.20.192.0/24", "10.20.191.0/26", "10.21.128.0/18"]
TARGET = ipaddress.ip_network("10.20.128.0/18")
OVER = sorted(c for c in CIDRS if ipaddress.ip_network(c).overlaps(TARGET))
SMALLEST = min((ipaddress.ip_network(c) for c in CIDRS if c not in OVER), key=lambda n: n.num_addresses)
USABLE = SMALLEST.num_addresses - 5          # AWS reserves 5 addresses in every subnet


@task("cidr", f"""A VPC already has a subnet 10.20.128.0/18. Here are six candidate CIDR blocks:
{chr(10).join(CIDRS)}
1) Which of them overlap 10.20.128.0/18?
2) Of the ones that do not overlap, take the smallest. As an AWS VPC subnet, how many usable IPv4 addresses would it have?
Answer as JSON: {{"overlap": [list of CIDR strings], "usable": integer}}""",
      json.dumps({"overlap": OVER, "usable": USABLE}))
def check_cidr(ans):
    a = as_json(ans)
    ok = sorted(a["overlap"]) == OVER and int(a["usable"]) == USABLE
    return ok, f"overlap={sorted(a['overlap'])} usable={a['usable']}"


# 2. jq filter over pod JSON
rnd = random.Random(20261210)
PODS = {"items": [{"metadata": {"name": f"{svc}-{rnd.randrange(16**5):05x}"},
                   "status": {"containerStatuses": [{"name": c, "restartCount": rnd.choice([0, 0, 0, 1, 2, 3, 4, 7, 12])}
                                                    for c in ("app", "proxy")[:rnd.choice([1, 2])]]}}
                  for svc in ("api", "web", "worker", "cart", "auth", "search", "billing", "mailer", "cache", "queue",
                              "geo", "media")]}
_tot = {p["metadata"]["name"]: sum(c["restartCount"] for c in p["status"]["containerStatuses"]) for p in PODS["items"]}
JQ_EXPECT = [n for n, t in sorted(_tot.items(), key=lambda kv: (-kv[1], kv[0])) if t > 3]


@task("jq", f"""Here is the output of `kubectl get pods -o json` (trimmed):
{json.dumps(PODS, indent=1)}
Write one jq filter that prints, one per line as raw strings (as with jq -r), the names of pods whose restartCount
summed over all their containers is greater than 3, sorted by that sum from highest to lowest, ties by name A to Z.
Give only the filter, without `jq -r` and without quotes around it.""",
      '[.items[] | {n: .metadata.name, t: ([.status.containerStatuses[].restartCount] | add)} | select(.t > 3)]'
      ' | sort_by(-.t, .n) | .[].n')
def check_jq(ans):
    f = ans.strip().strip("`").strip()
    if f.startswith("jq "):
        return False, "answer included the jq command"
    p = subprocess.run(["jq", "-r", f], input=json.dumps(PODS), capture_output=True, text=True, timeout=10)
    got = p.stdout.split()
    return p.returncode == 0 and got == JQ_EXPECT, f"exit={p.returncode} got={got} want={JQ_EXPECT}"


# 3. regex for a Kubernetes DNS-1123 label
GOOD = ["a", "web-1", "1abc", "x-y-z9", "a" * 63, "0", "a--b"]
BAD = ["", "-web", "web-", "Web", "web_1", "a" * 64, "web.1", "we b", "web\n"]


@task("regex", """Write a Python regular expression that, used with re.fullmatch, accepts exactly the strings that are valid
Kubernetes DNS-1123 label names (the rule for most object names and namespaces): at most 63 characters, only lowercase
letters, digits and '-', starting and ending with a letter or digit. Give only the pattern, with no quotes or r prefix.""",
      r"[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?")
def check_regex(ans):
    pat = ans.strip().strip("`").strip()
    if pat[:2] in ('r"', "r'"):
        pat = pat[2:-1]
    rx = re.compile(pat)
    wrong = [s for s in GOOD if not rx.fullmatch(s)] + [s for s in BAD if rx.fullmatch(s)]
    return not wrong, f"wrong on {len(wrong)}: {[w[:10] + ('...' if len(w) > 10 else '') for w in wrong]}"


# 4. cron schedule, checked by expanding it over February 2027 (starts on a Monday)
NAMES = {n: i for i, n in enumerate(["sun", "mon", "tue", "wed", "thu", "fri", "sat"])} | \
        {n: i + 1 for i, n in enumerate(["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"])}


def cron_field(f, lo, hi):
    f = re.sub(r"[A-Za-z]{3}", lambda m: str(NAMES[m.group().lower()]), f)    # MON-FRI, JAN and the like
    vals = set()
    for part in f.split(","):
        step = 1
        if "/" in part:
            part, s = part.split("/")
            step = int(s)
        if part == "*":
            a, b = lo, hi
        elif "-" in part:
            a, b = map(int, part.split("-"))
        else:
            a = b = int(part)
            if step > 1:
                b = hi
        vals |= set(range(a, b + 1, step))
    return vals


def cron_times(expr):
    m, h, dom, mon, dow = expr.split()
    M, H, D, MO = cron_field(m, 0, 59), cron_field(h, 0, 23), cron_field(dom, 1, 31), cron_field(mon, 1, 12)
    W = {d % 7 for d in cron_field(dow, 0, 7)}
    t, end, hits = dt.datetime(2027, 2, 1), dt.datetime(2027, 3, 1), set()
    while t < end:
        dom_ok, dow_ok = t.day in D, (t.isoweekday() % 7) in W
        day_ok = (dom_ok or dow_ok) if (dom != "*" and dow != "*") else (dom_ok and dow_ok)
        if day_ok and t.month in MO and t.hour in H and t.minute in M:
            hits.add(t)
        t += dt.timedelta(minutes=1)
    return hits


CRON_EXPECT = {t for t in cron_times("* * * * *") if t.isoweekday() <= 5 and t.minute % 15 == 0
               and dt.time(9, 0) <= t.time() <= dt.time(17, 45)}


@task("cron", """Write the schedule for a Kubernetes CronJob (standard 5-field cron, no seconds, no @macros) that runs every
15 minutes from 09:00 to 17:45 inclusive (09:00, 09:15, ..., 17:45), Monday to Friday only. Give only the 5 fields.""",
      "*/15 9-17 * * 1-5")
def check_cron(ans):
    expr = ans.strip().strip("`").strip().strip('"').strip("'")
    got = cron_times(expr)
    return got == CRON_EXPECT, f"'{expr}' fires {len(got)} times in Feb 2027, want {len(CRON_EXPECT)}"


# 5. fix a buggy Python function; the tests run in a subprocess with an empty environment
BUGGY = '''import re

def parse_duration(s):
    """'1h30m15s' -> 5415. Units h, m, s, each at most once, in that order. Raise ValueError on anything else."""
    total = 0
    for value, unit in re.findall(r"(\\d)([hms])", s):
        total += int(value) * {"h": 3600, "m": 60, "s": 1}[unit]
    return total
'''
TESTS = '''
cases = {"1h30m15s": 5415, "90s": 90, "12h": 43200, "2h5s": 7205, "45m": 2700, "100m": 6000}
for s, want in cases.items():
    assert parse_duration(s) == want, (s, parse_duration(s), want)
for bad in ["", "5x", "10m10", "h", "1h 2m", "-5s", "5m1h", "1h1h"]:
    try:
        parse_duration(bad)
    except ValueError:
        continue
    raise AssertionError("no ValueError for " + repr(bad))
print("ALLPASS")
'''


@task("python_fix", f"""This function is used to parse timeout settings, but it gives wrong results. Fix it so it meets its
docstring exactly. Return the complete fixed module (imports and function), standard library only.

{BUGGY}""", '''import re

def parse_duration(s):
    m = re.fullmatch(r"(?:(\\d+)h)?(?:(\\d+)m)?(?:(\\d+)s)?", s)
    if not s or not m:
        raise ValueError(s)
    h, mi, se = (int(x) if x else 0 for x in m.groups())
    return h * 3600 + mi * 60 + se
''')
def check_python_fix(ans):
    code = re.sub(r"^```(?:python)?\s*|\s*```$", "", ans.strip())
    with tempfile.TemporaryDirectory() as d:
        f = pathlib.Path(d) / "t.py"
        f.write_text(code + "\n" + TESTS)
        try:
            p = subprocess.run([sys.executable, "-I", str(f)], capture_output=True, text=True, timeout=10,
                               env={"PATH": "/usr/bin:/bin"}, cwd=d)
        except subprocess.TimeoutExpired:
            return False, "timed out"
    last = (p.stdout.strip().splitlines() or [""])[-1] if p.returncode == 0 else (p.stderr.strip().splitlines() or [""])[-1]
    return p.returncode == 0 and "ALLPASS" in p.stdout, last[:200]


# 6. find the pod with the most OOMKilled events in 400 event lines
rnd = random.Random(7)
_pods = [f"{s}-{rnd.randrange(16**5):05x}-{rnd.randrange(16**4):04x}" for s in ("api", "web", "worker", "etl", "cart", "auth")]
_t0, LINES = dt.datetime(2026, 12, 3, 6, 0, 0), []
for i in range(400):
    pod = rnd.choice(_pods)
    reason = rnd.choices(["Pulled", "Started", "Unhealthy", "BackOff", "Killing", "OOMKilled"], [5, 5, 3, 2, 2, 1])[0]
    if pod.startswith("etl") and reason in ("Unhealthy", "BackOff") and rnd.random() < 0.5:
        reason = "OOMKilled"
    LINES.append(f"{(_t0 + dt.timedelta(seconds=37 * i + rnd.randrange(30))).isoformat()}Z prod/{pod} {reason}")
_oom = {}
for ln in LINES:
    ts, pod, reason = ln.split()
    if reason == "OOMKilled":
        _oom.setdefault(pod.split("/")[1], []).append(ts)
_top = sorted(_oom.items(), key=lambda kv: -len(kv[1]))
assert len(_top) > 1 and len(_top[0][1]) > len(_top[1][1])      # one clear winner
OOM_EXPECT = {"pod": _top[0][0], "count": len(_top[0][1]), "first": _top[0][1][0]}


@task("logs", f"""Below are 400 Kubernetes event lines: timestamp, namespace/pod, reason.
Which pod had the most OOMKilled events, how many did it have, and what is the timestamp of its first OOMKilled event?
Answer as JSON: {{"pod": "pod name without namespace", "count": integer, "first": "timestamp exactly as written"}}

{chr(10).join(LINES)}""", json.dumps(OOM_EXPECT))
def check_logs(ans):
    a = as_json(ans)
    ok = a.get("pod") == OOM_EXPECT["pod"] and int(a.get("count", -1)) == OOM_EXPECT["count"] and a.get("first") == OOM_EXPECT["first"]
    return ok, f"got {a} want {OOM_EXPECT}"


# 7. scheduler request math, including the init-container rule
DEPLOY = """apiVersion: apps/v1
kind: Deployment
metadata:
  name: reports
spec:
  replicas: 3
  selector:
    matchLabels: {app: reports}
  template:
    metadata:
      labels: {app: reports}
    spec:
      initContainers:
      - name: migrate
        image: ghcr.io/example/reports-migrate:2.1.0
        resources:
          requests: {cpu: "1", memory: 256Mi}
      containers:
      - name: app
        image: ghcr.io/example/reports:2.1.0
        resources:
          requests: {cpu: 250m, memory: 512Mi}
          limits: {cpu: "2", memory: 2Gi}
      - name: exporter
        image: ghcr.io/example/reports-exporter:0.9.3
        resources:
          requests: {cpu: "0.5", memory: 1Gi}
          limits: {cpu: "1", memory: 1Gi}
"""


def cpu_m(v):
    return int(v[:-1]) if str(v).endswith("m") else int(float(v) * 1000)


def mem_mi(v):
    return int(v[:-2]) * 1024 if v.endswith("Gi") else int(v[:-2])


_spec = yaml.safe_load(DEPLOY)["spec"]
_pod = _spec["template"]["spec"]
_app_cpu = sum(cpu_m(c["resources"]["requests"]["cpu"]) for c in _pod["containers"])
_app_mem = sum(mem_mi(c["resources"]["requests"]["memory"]) for c in _pod["containers"])
_init_cpu = max(cpu_m(c["resources"]["requests"]["cpu"]) for c in _pod["initContainers"])
_init_mem = max(mem_mi(c["resources"]["requests"]["memory"]) for c in _pod["initContainers"])
REQ_EXPECT = {"cpu_millicores": _spec["replicas"] * max(_app_cpu, _init_cpu),       # effective pod request rule
              "memory_mib": _spec["replicas"] * max(_app_mem, _init_mem)}


@task("requests", f"""When all replicas of this Deployment are scheduled, what are the total CPU and memory requests the
Kubernetes scheduler accounts for, across all replicas? Use the scheduler's effective pod request rules.
Answer as JSON: {{"cpu_millicores": integer, "memory_mib": integer}}

{DEPLOY}""", json.dumps(REQ_EXPECT))
def check_requests(ans):
    a = as_json(ans)
    ok = int(a["cpu_millicores"]) == REQ_EXPECT["cpu_millicores"] and int(a["memory_mib"]) == REQ_EXPECT["memory_mib"]
    return ok, f"got {a} want {REQ_EXPECT}"


# 8. fix a Deployment that kubectl rejects
BROKEN = """apiVersion: apps/v1
kind: Deployment
metadata:
  name: checkout
spec:
  replicas: 2
  selector:
    matchLabels:
      app: checkout
  template:
    metadata:
      labels:
        app: check-out
        tier: web
    spec:
      containers:
      - name: app
        image: ghcr.io/example/checkout:1.4.2
        ports:
        - containerPort: "8080"
        env:
        - name: WORKERS
          value: 4
        - name: DEBUG
          value: false
"""


@task("yaml_fix", f"""`kubectl apply` rejects this Deployment. Fix every error so it would be accepted. Keep its Service working
(the Service selects app: checkout), and keep the image and the replica count. Return the complete fixed YAML.

{BROKEN}""", BROKEN.replace("app: check-out", "app: checkout").replace('"8080"', "8080")
      .replace("value: 4", 'value: "4"').replace("value: false", 'value: "false"'))
def check_yaml_fix(ans):
    d = yaml.safe_load(re.sub(r"^```(?:ya?ml)?\s*|\s*```$", "", ans.strip()))
    spec, pod = d["spec"], d["spec"]["template"]
    c = pod["spec"]["containers"][0]
    sel, labels = spec["selector"]["matchLabels"], pod["metadata"]["labels"]
    env = {e["name"]: e.get("value") for e in c.get("env", [])}
    problems = [msg for ok, msg in [
        (d.get("kind") == "Deployment" and spec.get("replicas") == 2, "kind or replicas changed"),
        (c.get("image") == "ghcr.io/example/checkout:1.4.2", "image changed"),
        (labels.get("app") == "checkout" and sel.get("app") == "checkout", "app label is not checkout"),
        (all(labels.get(k) == v for k, v in sel.items()), "selector does not match template labels"),
        (c["ports"][0]["containerPort"] == 8080 and type(c["ports"][0]["containerPort"]) is int, "containerPort not the integer 8080"),
        (isinstance(env.get("WORKERS"), str) and env["WORKERS"] == "4", "WORKERS value not the string 4"),
        (isinstance(env.get("DEBUG"), str) and env["DEBUG"].lower() == "false", "DEBUG value not the string false"),
    ] if not ok]
    return not problems, "; ".join(problems) or "all 7 checks pass"


# ---------- calling the API ----------
def http(method, path, body=None, openai=False):
    head = {"authorization": f"Bearer {OPENAI_KEY}"} if openai else {"x-api-key": KEY, "anthropic-version": "2023-06-01"}
    req = urllib.request.Request((OPENAI_API if openai else API) + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers=head | {"content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=900) as r:
        return json.load(r)


def one_call(model, prompt):
    """One question, one answer, in the shape of Claude's response. Both get the prompt, the output limit and nothing else."""
    if not model.startswith("gpt-"):
        return http("POST", "/messages", {"model": model, "max_tokens": MAX_TOKENS,
                                          "messages": [{"role": "user", "content": prompt}]})
    r = http("POST", "/responses", {"model": model, "max_output_tokens": MAX_TOKENS, "input": prompt}, openai=True)
    text = "".join(c.get("text", "") for o in r.get("output", []) if o.get("type") == "message"
                   for c in o.get("content", []) if c.get("type") == "output_text")
    u = r.get("usage") or {}
    return {"model": r.get("model"), "stop_reason": r.get("status"), "content": [{"type": "text", "text": text}],
            "usage": {"input_tokens": u.get("input_tokens", 0), "output_tokens": u.get("output_tokens", 0)}}   # with its thinking


def ask(model, prompt):
    if MOCK:
        name = next(n for n, t in TASKS.items() if t["prompt"] == prompt)
        ref = TASKS[name]["reference"]
        if model == "claude-sonnet-5-5" and name == "requests":
            ref = json.dumps({"cpu_millicores": 2250, "memory_mib": 4608})   # the classic mistake, so a failure path is tested
        return {"model": model, "stop_reason": "end_turn", "content": [{"type": "text", "text": f"<answer>{ref}</answer>"}],
                "usage": {"input_tokens": 1000, "output_tokens": 500}}, 1
    for attempt in range(1, 6):
        try:
            return one_call(model, prompt), attempt
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 529) and attempt < 5:
                time.sleep(15 * attempt)
                continue
            return {"error": f"HTTP {e.code}: {e.read()[:300].decode(errors='replace')}"}, attempt
        except (urllib.error.URLError, TimeoutError) as e:
            if attempt < 5:
                time.sleep(15 * attempt)
                continue
            return {"error": f"{type(e).__name__}: {e}"}, attempt


def run_model(model):
    rows = []
    for name, t in TASKS.items():
        t0 = time.time()
        resp, attempts = ask(model, t["prompt"])
        secs = time.time() - t0
        u = resp.get("usage", {})
        inp = u.get("input_tokens", 0) + u.get("cache_creation_input_tokens", 0) + u.get("cache_read_input_tokens", 0)
        outp = u.get("output_tokens", 0)
        pi, po = PRICE[model]
        cost = (inp * pi + outp * po) / 1e6
        text = "".join(b.get("text", "") for b in resp.get("content", []) if b.get("type") == "text")
        (OUT / "answers" / f"{model}__{name}.txt").write_text(text or resp.get("error", ""))
        found = re.findall(r"<answer>(.*?)</answer>", text, re.S)
        if "error" in resp:
            ok, detail = False, resp["error"][:200]
        elif not found:
            ok, detail = False, f"no <answer> tags (stop_reason {resp.get('stop_reason')})"
        else:
            try:
                ok, detail = t["check"](found[-1])
            except Exception as e:                      # an answer that can't even be parsed is wrong, not a crash
                ok, detail = False, f"{type(e).__name__}: {str(e)[:150]}"
        rows.append({"model": model, "task": name, "correct": ok, "detail": detail.replace("\t", " ").replace("\n", " "),
                     "input_tokens": inp, "output_tokens": outp, "cost_usd": round(cost, 6), "seconds": round(secs, 1),
                     "stop_reason": resp.get("stop_reason", "error"), "attempts": attempts,
                     "served_model": resp.get("model", "")})
        print(f"{model:18} {name:11} {'PASS' if ok else 'FAIL'}  out={outp:6} ${cost:.4f} {secs:6.1f}s  {detail[:90]}", flush=True)
    return rows


def main():
    (OUT / "answers").mkdir(parents=True, exist_ok=True)
    print(f"start {dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds')} | mock={MOCK} | python {platform.python_version()}"
          f" | runner {os.environ.get('RUNNER_NAME', 'local')} | run {os.environ.get('GITHUB_RUN_ID', '-')}")
    if MOCK:
        models = [{"id": m, "created_at": "mock"} for m in MODELS]
    else:
        listed = {m["id"]: m for m in http("GET", "/models?limit=100").get("data", [])}
        g = http("GET", "/models/gpt-6.3-astra", openai=True)
        listed[g["id"]] = {"id": g["id"], "display_name": g["id"], "created_at": g.get("created")}
        models = [{k: listed.get(m, {}).get(k) for k in ("id", "display_name", "created_at")} | {"id": m} for m in MODELS]
    (OUT / "models.json").write_text(json.dumps(models, indent=1))
    for m in models:
        print("model", m["id"], "| listed:", m.get("display_name"), "| created_at:", m.get("created_at"))
    (OUT / "prompts.json").write_text(json.dumps({n: t["prompt"] for n, t in TASKS.items()}, indent=1))
    with cf.ThreadPoolExecutor(len(MODELS)) as ex:          # one thread per model; each asks its 8 tasks in order
        rows = [r for rs in ex.map(run_model, MODELS) for r in rs]
    cols = list(rows[0])
    (OUT / "results.tsv").write_text("\t".join(cols) + "\n" + "".join("\t".join(str(r[c]) for c in cols) + "\n" for r in rows))
    lines = [f"{'model':18} {'correct':>7} {'cost $':>9} {'$ per correct':>13} {'out tokens':>10} {'median s':>8}"]
    for m in MODELS:
        rs = [r for r in rows if r["model"] == m]
        ok = sum(r["correct"] for r in rs)
        cost = sum(r["cost_usd"] for r in rs)
        per = f"{cost / ok:.4f}" if ok else "-"
        lines.append(f"{m:18} {ok:>5}/{len(rs)} {cost:>9.4f} {per:>13} {sum(r['output_tokens'] for r in rs):>10}"
                     f" {statistics.median(r['seconds'] for r in rs):>8.1f}")
    lines += ["", "task grid (P = correct, F = wrong):", f"{'task':11} " + " ".join(SHORT[m].ljust(6) for m in MODELS)]
    for n in TASKS:
        lines.append(f"{n:11} " + " ".join(("P" if next(r for r in rows if r['model'] == m and r['task'] == n)['correct'] else "F").ljust(6) for m in MODELS))
    lines.append(f"\ntotal cost this run: ${sum(r['cost_usd'] for r in rows):.4f} (list prices x the usage each response reported)")
    (OUT / "summary.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
