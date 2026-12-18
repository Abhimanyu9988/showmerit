"""Reads what the Collector received and writes plain facts: spans per request, span names, metric names."""
import collections, json, sys
traces, metrics = collections.defaultdict(list), collections.defaultdict(set)
versions, db = set(), set()
def attrs(x): return {a["key"]: next(iter(a["value"].values()), None) for a in x.get("attributes", [])}
for line in open(sys.argv[1]):
    d = json.loads(line)
    for r in d.get("resourceSpans", []):
        res = attrs(r["resource"]); svc = res.get("service.name")
        versions.add(res.get("telemetry.distro.version"))
        for s in r["scopeSpans"]:
            for sp in s["spans"]:
                traces[sp["traceId"]].append(f'{svc} kind={sp["kind"]} {sp["name"]}')
                a = attrs(sp)
                if any(k.startswith("db.") for k in a):
                    db.add(" ".join(f"{k}={a[k]}" for k in sorted(a) if k.startswith("db.") or k.startswith("server.")))
    for r in d.get("resourceMetrics", []):
        svc = attrs(r["resource"]).get("service.name")
        for s in r["scopeMetrics"]:
            for m in s["metrics"]: metrics[m["name"]].add(svc)
requests = {t: s for t, s in traces.items() if any("/orders/{id}" in x for x in s)}
print("agent version reported:", ", ".join(sorted(str(v) for v in versions)))
print("requests with a trace:", len(requests))
print("spans per request (spans: requests):", dict(sorted(collections.Counter(len(s) for s in requests.values()).items())))
print("span sets seen:")
for k, n in collections.Counter(tuple(sorted(s)) for s in requests.values()).most_common():
    print(f"  {n} requests"); [print("   ", x) for x in k]
print("other traces:", len(traces) - len(requests))
print("database span attributes:"); [print("  ", x) for x in sorted(db)]
print("metric names:", len(metrics))
for m in sorted(metrics): print("  ", m, ",".join(sorted(str(x) for x in metrics[m])))
