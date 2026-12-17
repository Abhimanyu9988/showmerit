import json, os, re, subprocess, sys, time, urllib.request, collections
OUT = sys.argv[1]
QUEUE = "    sending_queue:\n      sizer: bytes\n      queue_size: 134217728\n"
PART = "        flush_timeout: 5s\n        partition:\n          metadata_keys: [project_id]\n"
def b(s): return QUEUE + "      batch:\n" + "".join(f"        {l}\n" for l in s) + PART
CASES = {
 "0-batch-processor-today": None,
 "1-items-max-only": b(["sizer: items", "max_size: 24"]),
 "2-items-min-and-max": b(["sizer: items", "min_size: 24", "max_size: 24"]),
 "3-bytes-max-only": b(["max_size: 7000000"]),
 "4-bytes-min-and-max": b(["min_size: 6000000", "max_size: 7000000"]),
}
BP = "  batch:\n    timeout: 5s\n    send_batch_size: 24\n    send_batch_max_size: 24\n    metadata_keys: [project_id]\n    metadata_cardinality_limit: 10000\n"
def conf(name, sq):
    topic = "t" + name[0]
    return topic, f"""receivers:
  otlp:
    protocols:
      http:
        endpoint: 127.0.0.1:4318
        include_metadata: true
        max_request_body_size: 33554432
processors:
  memory_limiter: {{check_interval: 1s, limit_mib: 1024, spike_limit_mib: 256}}
{BP if sq is None else ''}exporters:
  kafka:
    brokers: ["localhost:9092"]
    traces:
      topic: {topic}
      encoding: otlp_proto
      message_key_from_metadata_key: project_id
    producer:
      max_message_bytes: 8388608
{sq or QUEUE}    record_partitioner:
      sticky_key:
        hasher: murmur2
service:
  telemetry: {{metrics: {{level: none}}}}
  pipelines:
    traces:
      receivers: [otlp]
      processors: [memory_limiter{', batch' if sq is None else ''}]
      exporters: [kafka]
"""
def varint(d, i):
    s = v = 0
    while True:
        c = d[i]; i += 1; v |= (c & 127) << s; s += 7
        if c < 128: return v, i
def fields(d):
    i = 0
    while i < len(d):
        t, i = varint(d, i); w = t & 7
        if w == 0: v, i = varint(d, i)
        elif w == 1: v = d[i:i+8]; i += 8
        elif w == 2: n, i = varint(d, i); v = d[i:i+n]; i += n
        elif w == 5: v = d[i:i+4]; i += 4
        yield t >> 3, v
def spans(d):
    return sum(1 for f, rs in fields(d) if f == 1 for g, ss in fields(rs) if g == 2 for h, _ in fields(ss) if h == 2)
def send(project, n, size, base):
    now = time.time_ns()
    sp = [{"traceId": f"{base+i:032x}", "spanId": f"{base+i:016x}", "name": "s", "kind": 1, "startTimeUnixNano": str(now),
           "endTimeUnixNano": str(now+1), "attributes": [{"key": "msg", "value": {"stringValue": "x"*size}}]} for i in range(n)]
    r = urllib.request.Request("http://127.0.0.1:4318/v1/traces", json.dumps({"resourceSpans": [{"scopeSpans": [{"spans": sp}]}]}).encode(),
        {"Content-Type": "application/json", "project_id": project})
    urllib.request.urlopen(r, timeout=20).read()
rows = []
for name, sq in CASES.items():
    topic, c = conf(name, sq); p = f"{OUT}/{name}.yaml"; open(p, "w").write(c)
    subprocess.run(["docker","exec","rp","rpk","topic","create",topic,"-p","3","-c","max.message.bytes=8388608"], check=True, capture_output=True)
    log = open(f"{OUT}/{name}.log", "w+"); pr = subprocess.Popen([".bin/otelcol-contrib", "--config", p], stdout=log, stderr=log)
    up = False
    for _ in range(40):
        time.sleep(.5)
        if pr.poll() is not None: break
        if "Everything is ready" in open(log.name).read(): up = True; break
    if not up:
        pr.kill(); pr.wait(); t = open(log.name).read(); m = re.search(r".*max_size.*", t)
        rows.append({"case": name, "starts": False, "exit": pr.returncode, "message": (m.group(0) if m else t[-600:]).strip()}); print(rows[-1], flush=True); continue
    sent = collections.Counter(); base = 1
    # small spans (about 1 KB), 30 requests of 10 for two projects, then one request of 64 large spans (272 KiB each) per project
    for phase, reqs, n, size in (("small", 30, 10, 900), ("large", 1, 64, 272*1024)):
        for _ in range(reqs):
            for proj in ("p1", "p2"): send(proj, n, size, base); base += n; sent[proj] += n
        time.sleep(8)
    pr.terminate(); pr.wait(30)
    raw = subprocess.run(["docker","exec","rp","rpk","topic","consume",topic,"-o",":end","-f","%k %v{base64}\n"], capture_output=True, text=True, timeout=180).stdout
    import base64
    recs = [(l.split(" ", 1)[0], base64.b64decode(l.split(" ", 1)[1])) for l in raw.splitlines() if " " in l]
    got = collections.Counter(); sm = []; lg = []
    for k, v in recs:
        n = spans(v); got[k] += n; (lg if len(v)/n > 50000 else sm).append((n, len(v)))
    rows.append({"case": name, "starts": True, "sent": dict(sent), "arrived_by_key": dict(got),
      "small_records": len(sm), "small_spans_per_record": [min(x[0] for x in sm), max(x[0] for x in sm)] if sm else None, "small_bytes_per_record": [min(x[1] for x in sm), max(x[1] for x in sm)] if sm else None,
      "large_records": len(lg), "large_spans_per_record": [min(x[0] for x in lg), max(x[0] for x in lg)] if lg else None, "largest_record_bytes": max(x[1] for x in lg) if lg else None,
      "errors": len(re.findall(r"\terror\t", open(log.name).read()))})
    print(rows[-1], flush=True)
json.dump(rows, open(f"{OUT}/results.json", "w"), indent=1)
