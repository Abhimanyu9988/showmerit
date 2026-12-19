#!/usr/bin/env python3
"""Compare, for one arm: Flink's restartingTimeTotal (REST, every second), the JobManager log's own state changes, and what the receiver sent."""
import json, pathlib, re, sys, datetime as dt
d = pathlib.Path(sys.argv[1])
rest = [l.split() for l in (d / "rest.log").read_text().splitlines()]
rest = [(float(r[0]), r[1], r[2], r[3]) for r in rest if len(r) == 4]
loss = [l.split() for l in (d / "losses.txt").read_text().splitlines()]
pts = {}
for l in (d / "metrics.jsonl").read_text().splitlines():
    for rm in json.loads(l)["resourceMetrics"]:
        for sm in rm["scopeMetrics"]:
            for m in sm["metrics"]:
                if m["name"] in ("flink.job.restarting.time", "flink.job.restart.count"):
                    s = m.get("sum") or m.get("gauge")
                    for p in s["dataPoints"]:
                        pts.setdefault(m["name"], []).append((int(p["timeUnixNano"]) / 1e9, int(p.get("asInt", p.get("asDouble", 0)))))
                    pts[m["name"] + " meta"] = (m.get("unit"), "sum" if "sum" in m else "gauge", s.get("isMonotonic"), s.get("aggregationTemporality"))
name = "flink.job.restarting.time"
print("receiver sent", name + ":", len(pts.get(name, [])), "points, unit/type/monotonic/temporality:", pts.get(name + " meta"), "| scrapes (restart count points):", len(pts.get("flink.job.restart.count", [])))
stretches, since = [], None
for l in (d / "states.txt").read_text().splitlines():
    t = re.match(r"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d,\d{3})", l)
    if not t: continue
    t = dt.datetime.strptime(t[1], "%Y-%m-%d %H:%M:%S,%f").replace(tzinfo=dt.timezone.utc).timestamp()
    if "to RESTARTING" in l: since = t
    elif since and "from state RESTARTING" in l: stretches.append((since, t)); since = None
def at(series, t, last=True):
    v = [x for x in series if x[0] <= t]
    return v[-1][1] if v else None
total = [(r[0], int(float(r[3]))) for r in rest if r[3].lstrip("-").replace(".", "").isdigit()]
print("loss  how   left RUNNING after  RESTARTING by the log  REST total +  receiver +  restarts +  seconds REST state said RESTARTING  10 s scrapes inside RESTARTING")
for a, b in zip(loss, loss[1:]):
    t0, t1 = float(a[2]), float(b[2])
    s = [x for x in stretches if t0 <= x[0] < t1]
    inc = lambda ser: (at(ser, t1 - 1) - at(ser, t0)) if ser and at(ser, t0) is not None else None
    cnt = [(r[0], int(r[2])) for r in rest if r[2].isdigit()]
    sc = sum(any(x <= p[0] < y for x, y in s) for p in pts.get("flink.job.restart.count", []))
    print(a[0], a[1], f"{s[0][0] - t0:.1f} s" if s else "-", " + ".join(f"{y - x:.2f}" for x, y in s) + " s", f"{inc(total)} ms", f"{inc(pts.get(name, []))} ms", inc(cnt),
          sum(1 for r in rest if t0 <= r[0] < t1 and r[1] == "RESTARTING"), sc, sep="\t")
if total and pts.get(name): print("end: REST restartingTimeTotal", total[-1][1], "ms | receiver's last point", pts[name][-1][1], "ms | sum of the log's stretches", round(sum(y - x for x, y in stretches) * 1000), "ms")
else: print("end: restartingTimeTotal in Flink's REST API:", rest[-1][3], "| receiver points:", len(pts.get(name, [])))
