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

def rest(d):
    """rest.log, one line a second: time, job state, vertices RUNNING, completed checkpoints, numRestarts, TaskManagers known."""
    rows = []
    for l in open(f"{d}/rest.log"):
        f = l.split()
        if len(f) == 6 and f[3].isdigit():
            rows.append((float(f[0]), f[1], f[2], int(f[3]), f[4], f[5]))
    return rows

def receiver(d):
    """What the OpenTelemetry Flink receiver exported, per scrape: {time: [restarts, completed checkpoints]}."""
    out, name, done = {}, None, False
    if not os.path.exists(f"{d}/otel.log"):
        return []
    for l in open(f"{d}/otel.log", errors="replace"):
        l = l.strip()
        if l.startswith("-> Name: "):
            name, done = l[9:], False
        elif l.startswith("-> checkpoint: "):
            done = "completed" in l
        elif l.startswith("Timestamp: "):
            ts = datetime.strptime(l[11:30], "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc).timestamp()
        elif l.startswith("Value: "):
            if name == "flink.job.restart.count":
                out.setdefault(ts, [None, None])[0] = int(l[7:])
            elif name == "flink.job.checkpoint.count" and done:
                out.setdefault(ts, [None, None])[1] = int(l[7:])
    return [(t, *v) for t, v in sorted(out.items())]

def signals(d, k0, k1):
    """For one deletion: what each signal showed. Seconds after the deletion."""
    rows = [r for r in rest(d) if k0 <= r[0] < k1]
    still = next((r[0] - k0 for r in rows if r[1] != "RUNNING"), None)
    stale = sum(1 for r in rows if r[1] == "RUNNING" and r[2].split("/")[0] == r[2].split("/")[1] and (still is None or r[0] - k0 < still))
    # Flink's REST answers can be about 3 s old, so checkpoints it shows in the first 4 s finished before the deletion
    back = next((r[0] - k0 for r in rows if still is not None and r[0] - k0 > still and r[1] == "RUNNING" and r[2] == "2/2"), None)
    base = max([r[3] for r in rest(d) if r[0] < k0 + 4] or [0])
    ck = next((r[0] - k0 for r in rows if r[3] > base and r[0] > k0 + 4), None)
    rec = receiver(d)
    b = [x for x in rec if x[0] < k0 + 1]
    rr = next((t - k0 for t, n, _ in rec if b and n is not None and k0 + 1 <= t < k1 + 15 and n > (b[-1][1] or 0)), None)
    flat, run = 0, 1
    win = [c for t, _, c in rec if k0 - 12 <= t < k1 and c is not None]
    for a, c in zip(win, win[1:]):
        run = run + 1 if c == a else 1
        flat = max(flat, run)
    f = lambda v: "-" if v is None else f"{v:.1f}"
    return f(still), stale, f(back), f(ck), f(rr), flat

if sys.argv[1] == "--summary":
    root = sys.argv[2]
    print("arm\tflink\tdeletions\trestarts_per_deletion\ttimes_entering_RESTARTING\tnumRestarts_total")
    for a in sorted(os.listdir(root)):
        if os.path.exists(f"{root}/{a}/kills.tsv"):
            r = load(f"{root}/{a}")
            per = [int(float(x["after"])) - int(float(x["before"])) for x in r]
            rs = [sum(1 for s in x["states"] if s[2] == "RESTARTING") for x in r]
            print(a, open(f"{root}/{a}/flink-version.txt").read().split()[-1], len(r), ",".join(map(str, per)), ",".join(map(str, rs)), sum(per), sep="\t")
    print("\narm\tdeletion\tleft_RUNNING_s\tback_to_RUNNING_s\tnew_TaskManager_registered_s\tREST_first_not_RUNNING_s\tREST_samples_all_tasks_RUNNING_before_that\tREST_all_tasks_RUNNING_again_s\tnext_checkpoint_s\treceiver_restart_count_up_s\treceiver_scrapes_with_same_checkpoint_count")
    for a in sorted(os.listdir(root)):
        if os.path.exists(f"{root}/{a}/kills.tsv"):
            ks = [l.split("\t") for l in open(f"{root}/{a}/kills.tsv")][1:]
            for i, x in enumerate(load(f"{root}/{a}")):
                g = lambda want: next((f"{s[0]:.1f}" for s in x["states"] if s[2] == want), "-")
                reg = next((f"{t:.1f}" for t, s in x["reg"] if s.startswith("Registering")), "-")
                print(a, x["n"], g("RESTARTING"), g("RUNNING"), reg, *signals(f"{root}/{a}", float(ks[i][1]), float(ks[i + 1][1])), sep="\t")
else:
    d = sys.argv[1]
    with open(f"{d}/rest.tsv", "w") as f:
        f.write("time\tstate\ttasks_running\tcheckpoints_completed\tnumRestarts\ttaskmanagers\n")
        prev = None
        for r in rest(d):                                  # one line per change, not per second
            if r[1:] != prev:
                print(*r, sep="\t", file=f)
            prev = r[1:]
    with open(f"{d}/receiver.tsv", "w") as f:
        f.write("scrape\trestart_count\tcheckpoints_completed\n")
        for r in receiver(d):
            print(*r, sep="\t", file=f)
    for x in load(d):
        print(f"deletion {x['n']} {x['pod']}: numRestarts {x['before']} -> {x['after']}")
        ev = [(t, f"job {a} -> {b}") for t, a, b in x["states"]] + [(t, "log: " + s) for t, s in x["reg"]] + \
             [(t, f"FAILURE {n} (+{c} concurrent) task={tn} tm={tm}: {s}") for t, n, s, tn, tm, c in x["ex"]]
        for t, s in sorted(ev):
            print(f"  +{t:6.1f} s  {s}")
