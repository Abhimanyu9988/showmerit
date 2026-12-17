#!/usr/bin/env python3
"""Per TaskManager deletion: what the JobManager logged, and how many restarts Flink counted. Reads one arm's folder."""
import json, os, re, sys
from datetime import datetime, timezone

def load(d):
    kills = [l.rstrip("\n").split("\t") for l in open(f"{d}/kills.tsv")][1:]
    ex = json.load(open(f"{d}/exceptions.json")).get("exceptionHistory", {}).get("entries", [])
    log = []
    for l in open(f"{d}/jobmanager.log", errors="replace"):
        m = re.match(r"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d),(\d{3}) (\w+) +(\S+) +(?:\[\] - )?(.*)", l)
        if m:
            t = datetime.strptime(m[1], "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc).timestamp() + int(m[2]) / 1000
            log.append((t, m[5].strip().removeprefix("[] - ")))
    out = []
    for i, k in enumerate(kills[:-1]):
        t0, t1 = float(k[1]), float(kills[i + 1][1])
        win = [(t - t0, x) for t, x in log if t0 - 1 <= t < t1 - 1]
        out.append(dict(n=k[0], pod=k[2], before=k[3], after=kills[i + 1][3],
            states=[(t, *re.search(r"switched from state (\w+) to (\w+)", x).groups()) for t, x in win if x.startswith("Job ") and "switched from state" in x],
            reg=[(t, x[:150]) for t, x in win if re.search(r"Registering TaskManager|Closing TaskExecutor connection|no longer reachable|heartbeat.*timed out|Disconnect", x, re.I)],
            ex=sorted((e["timestamp"] / 1000 - t0, e["exceptionName"].split(".")[-1], (e.get("stacktrace") or "").split("\n")[0][:230], e.get("taskName"), e.get("taskManagerId"), len(e.get("concurrentExceptions") or []))
                      for e in ex if t0 - 1 <= e["timestamp"] / 1000 < t1 - 1)))
    return out

if sys.argv[1] == "--summary":
    root = sys.argv[2]
    print("arm\tflink\tdeletions\trestarts_per_deletion\ttimes_entering_RESTARTING\tnumRestarts_total")
    for a in sorted(os.listdir(root)):
        if os.path.exists(f"{root}/{a}/kills.tsv"):
            r = load(f"{root}/{a}")
            per = [int(float(x["after"])) - int(float(x["before"])) for x in r]
            rs = [sum(1 for s in x["states"] if s[2] == "RESTARTING") for x in r]
            print(a, open(f"{root}/{a}/flink-version.txt").read().split()[-1], len(r), ",".join(map(str, per)), ",".join(map(str, rs)), sum(per), sep="\t")
else:
    for x in load(sys.argv[1]):
        print(f"deletion {x['n']} {x['pod']}: numRestarts {x['before']} -> {x['after']}")
        ev = [(t, f"job {a} -> {b}") for t, a, b in x["states"]] + [(t, "log: " + s) for t, s in x["reg"]] + \
             [(t, f"FAILURE {n} (+{c} concurrent) task={tn} tm={tm}: {s}") for t, n, s, tn, tm, c in x["ex"]]
        for t, s in sorted(ev):
            print(f"  +{t:6.1f} s  {s}")
