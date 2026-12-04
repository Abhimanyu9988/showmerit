"""Read what the OpenTelemetry Collector wrote (metrics.json, OTLP JSON lines) and the step marks from run.sh.

Writes results.tsv (one row per my-node scrape) and summary.txt into the evidence folder, and exits 1 if the
Collector's data doesn't show the fault and the recovery.
Usage: python3 analyze.py evidence/local
"""
import json
import sys
from bisect import bisect_right

out = sys.argv[1]
WANT = ("bitcoin_blocks", "bitcoin_peers", "bitcoin_mempool_size", "bitcoin_verification_progress")


def fail(msg):
    print(f"CHECK FAILED: {msg}")
    sys.exit(1)


marks = {}
for line in open(f"{out}/marks.txt"):
    name, t = line.split()
    marks[name] = float(t)

series = {}  # (job, metric) -> sorted [(t, value)]
for line in open(f"{out}/metrics.json"):
    for rm in json.loads(line).get("resourceMetrics", []):
        res = {a["key"]: list(a["value"].values())[0] for a in rm["resource"].get("attributes", [])}
        job = res.get("service.name")
        for sm in rm.get("scopeMetrics", []):
            for m in sm.get("metrics", []):
                if m["name"] not in WANT:
                    continue
                for dp in (m.get("gauge") or m.get("sum") or {}).get("dataPoints", []):
                    if int(dp.get("flags", 0)) & 1 or not ("asDouble" in dp or "asInt" in dp):
                        continue  # staleness marker
                    v = float(dp.get("asDouble", dp.get("asInt")))
                    series.setdefault((job, m["name"]), []).append((int(dp["timeUnixNano"]) / 1e9, v))
for k in series:
    series[k].sort()

for job in ("my-node", "network-node"):
    for metric in ("bitcoin_blocks", "bitcoin_peers"):
        if not series.get((job, metric)):
            fail(f"no {metric} from {job} in the Collector's output")


def at(job, metric, t):
    s = series.get((job, metric), [])
    i = bisect_right([p[0] for p in s], t)
    return s[i - 1][1] if i else None


t0 = marks["healthy_start"]
fault, rec = marks["fault_start"], marks["recovery_start"]
my_times = [t for t, _ in series[("my-node", "bitcoin_blocks")]]
gaps = sorted(b - a for a, b in zip(my_times, my_times[1:]))
interval = gaps[len(gaps) // 2] if gaps else 0


def phase(t):
    if t < fault:
        return "healthy"
    if t < rec:
        return "fault"
    return "recovery"


rows = []
for t in my_times:
    if t < t0 - 15:
        continue
    myb, netb = at("my-node", "bitcoin_blocks", t), at("network-node", "bitcoin_blocks", t)
    rows.append({
        "t": t, "phase": phase(t), "my_blocks": myb, "network_blocks": netb,
        "blocks_behind": None if netb is None else netb - myb,
        "my_peers": at("my-node", "bitcoin_peers", t),
        "my_mempool": at("my-node", "bitcoin_mempool_size", t),
        "my_verification_progress": at("my-node", "bitcoin_verification_progress", t),
    })

with open(f"{out}/results.tsv", "w") as f:
    f.write("seconds_since_step1\tphase\tmy_node_blocks\tnetwork_node_blocks\tblocks_behind\tmy_node_peers\tmy_node_mempool_txs\tmy_node_verification_progress\n")
    for r in rows:
        fmt = lambda v: "" if v is None else (f"{v:.0f}" if float(v).is_integer() else f"{v:.6f}")
        f.write(f"{r['t'] - t0:.1f}\t{r['phase']}\t{fmt(r['my_blocks'])}\t{fmt(r['network_blocks'])}\t{fmt(r['blocks_behind'])}\t"
                f"{fmt(r['my_peers'])}\t{fmt(r['my_mempool'])}\t{fmt(r['my_verification_progress'])}\n")


def first(pred, after):
    for r in rows:
        if r["t"] >= after and pred(r):
            return r
    return None


fault_rows = [r for r in rows if r["phase"] == "fault"]
healthy_rows = [r for r in rows if r["phase"] == "healthy"]
peers0 = first(lambda r: r["my_peers"] == 0, fault)
behind1 = first(lambda r: (r["blocks_behind"] or 0) >= 1, fault)
max_behind = max((r["blocks_behind"] or 0) for r in fault_rows) if fault_rows else 0
my_blocks_in_fault = sorted({r["my_blocks"] for r in fault_rows})
vp_in_fault = sorted({round(r["my_verification_progress"], 6) for r in fault_rows if r["my_verification_progress"] is not None})
caught = first(lambda r: r["blocks_behind"] == 0 and (r["my_peers"] or 0) >= 1, rec)
mempool10 = first(lambda r: (r["my_mempool"] or 0) >= 10, marks["payments_sent"])
healthy_peers = sorted({r["my_peers"] for r in healthy_rows})
healthy_max_behind = max((r["blocks_behind"] or 0) for r in healthy_rows) if healthy_rows else None

lines = [
    f"scrape interval (median gap between my-node data points): {interval:.1f} s; my-node data points kept: {len(rows)}",
    f"healthy: my-node peers {healthy_peers}, most blocks behind {healthy_max_behind:.0f}",
    f"healthy: 10 payments sent on network-node -> Collector saw 10 in my-node's mempool after "
    + (f"{mempool10['t'] - marks['payments_sent']:.1f} s" if mempool10 else "NEVER"),
    f"fault: my-node blocks the Collector saw during the 60 s cut-off: {[int(b) for b in my_blocks_in_fault]}",
    f"fault: my-node verification progress during the cut-off: {vp_in_fault}",
    f"fault: first data point with my-node peers = 0: "
    + (f"{peers0['t'] - fault:.1f} s after the cut" if peers0 else "NEVER"),
    f"fault: first data point with my-node behind the network: "
    + (f"{behind1['t'] - fault:.1f} s after the cut ({behind1['blocks_behind']:.0f} block behind)" if behind1 else "NEVER"),
    f"fault: most blocks behind: {max_behind:.0f}",
    f"recovery: first data point with my-node caught up and a peer back: "
    + (f"{caught['t'] - rec:.1f} s after the network came back" if caught else "NEVER"),
]
if "caught_up_by_rpc" in marks:
    lines.append(f"recovery: my-node's own RPC showed it caught up {marks['caught_up_by_rpc'] - rec:.1f} s after the network came back")
open(f"{out}/summary.txt", "w").write("\n".join(lines) + "\n")
print("\n".join("   " + l for l in lines))

peers0 or fail("the Collector never saw my-node with 0 peers")
max_behind >= 12 or fail(f"expected my-node 12 blocks behind, saw {max_behind}")
len(my_blocks_in_fault) == 1 or fail("my-node's height moved while it was cut off")
caught or fail("the Collector never saw my-node catch up")
mempool10 or fail("the Collector never saw the 10 payments on my-node")
print("   CHECK PASSED")
