"""For each Collector version and case: one gateway Collector exports over gRPC to a backend Collector. Send requests of mixed sizes,
so that batches overflow max_size, and compare the span IDs the gateway answered 200 to with the span IDs that reached the backend.
Every case runs with the feature gate pdata.useProtoPooling off (the default) and on."""
import concurrent.futures as cf, http.client, json, os, re, shutil, signal, socket, subprocess, sys, tempfile, time, urllib.request

OUT, VERSIONS, REPEATS = sys.argv[1], sys.argv[2:], int(os.environ.get("REPEATS", "2"))
SQL = ("SELECT o.id, o.total, c.name FROM orders o JOIN customers c ON c.id = o.customer_id WHERE o.region = 'eu' " * 10)[:900]
ITEMS = "batch:\n        min_size: 1000\n        max_size: 2000\n"
BYTES = "batch:\n        sizer: bytes\n        min_size: 1000000\n        max_size: 3000000\n"          # the block in our article
SMALL_BIG = [500, 1800] * 30                  # 69,000 spans of about 100 bytes; 500 waiting + 1,800 new is over 2,000
SMALL_BIG_1K = [300, 2800] * 12               # 37,200 spans of about 1 KB; 300 waiting + 2,800 new is over 3,000,000 bytes
EVEN_1K = [100] * 120                         # 12,000 spans of about 1 KB, the load of our gRPC lab
CASES = [  # name, batch settings, queue on disk, spans per request, long spans, backend down while sending
    ("max-items-memory", ITEMS, False, SMALL_BIG, False, False),
    ("max-bytes-memory", BYTES, False, SMALL_BIG_1K, True, False),
    ("max-items-disk", ITEMS, True, SMALL_BIG, False, False),
    ("no-max-memory", "batch:\n        enabled: true\n", False, SMALL_BIG, False, False),
    ("max-bytes-memory-outage", BYTES, False, EVEN_1K, True, True)]
GATE = "pdata.useProtoPooling"


def gateway(d, p, batch, disk):
    ext = f"extensions:\n  file_storage:\n    directory: {d}/queue\n    create_directory: true\n" if disk else ""
    return f"""{ext}receivers:
  otlp:
    protocols:
      http:
        endpoint: 127.0.0.1:{p}
exporters:
  otlp:
    endpoint: 127.0.0.1:{p+1}
    tls:
      insecure: true
    retry_on_failure:
      max_interval: 5s
    sending_queue:
{"      storage: file_storage" + chr(10) if disk else ""}      sizer: items
      queue_size: 100000
      {batch}
service:
{"  extensions: [file_storage]" + chr(10) if disk else ""}  telemetry:
    metrics:
      readers:
        - pull:
            exporter:
              prometheus:
                host: 127.0.0.1
                port: {p+3}
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [otlp]
"""


def backend(d, p):
    return f"""receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 127.0.0.1:{p+1}
exporters:
  file:
    path: {d}/sink.json
service:
  telemetry:
    metrics:
      level: none
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [file]
"""


def up(port, t=40):
    end = time.time() + t
    while time.time() < end:
        try: socket.create_connection(("127.0.0.1", port), 1).close(); return
        except OSError: time.sleep(.1)
    raise SystemExit(f"nothing listens on {port}")


def metric(port, name):
    try: t = urllib.request.urlopen(f"http://127.0.0.1:{port}/metrics", timeout=3).read().decode()
    except OSError: return None
    v = [float(l.rsplit(" ", 1)[1]) for l in t.splitlines() if re.match(name + r"(__spans__)?(_total)?(\{| )", l)]
    return int(sum(v)) if v else None


def send(port, sizes, long_spans):
    ok, refused, n, c, t0 = set(), 0, 0, http.client.HTTPConnection("127.0.0.1", port, timeout=60), time.time()
    for r, size in enumerate(sizes):
        ids = [f"{n + i + 1:016x}" for i in range(size)]; n += size; now = time.time_ns()
        attrs = [{"key": "db.system.name", "value": {"stringValue": "postgresql"}}] + ([{"key": "db.query.text", "value": {"stringValue": SQL}}] if long_spans else [])
        spans = [{"traceId": s * 2, "spanId": s, "name": "SELECT orders", "kind": 3, "startTimeUnixNano": str(now), "endTimeUnixNano": str(now + 1000000), "attributes": attrs} for s in ids]
        body = json.dumps({"resourceSpans": [{"resource": {"attributes": [{"key": "service.name", "value": {"stringValue": "orders"}}]}, "scopeSpans": [{"spans": spans}]}]})
        time.sleep(max(0, t0 + r / 10 - time.time()))                        # at most 10 requests a second
        c.request("POST", "/v1/traces", body, {"Content-Type": "application/json"}); a = c.getresponse(); a.read()
        if a.status == 200: ok.update(ids)
        else: refused += size
    return ok, refused


def stop(x):
    x.send_signal(signal.SIGTERM)
    try: x.wait(60)
    except subprocess.TimeoutExpired: x.kill(); x.wait()


def one(version, p, case, gate, rep):
    name, batch, disk, sizes, long_spans, outage = case; b = f".bin/{version}/otelcol-contrib"; d = tempfile.mkdtemp(prefix="pool-")
    open(f"{d}/gw.yaml", "w").write(gateway(d, p, batch, disk)); open(f"{d}/be.yaml", "w").write(backend(d, p))
    if rep == 1 and version == VERSIONS[0] and not gate: open(f"{OUT}/config_{name}.yaml", "w").write(gateway("/tmp/lab", 4318, batch, disk))
    logname = f"{OUT}/log_{version}_{name}_{'on' if gate else 'off'}_{rep}.txt"; log = open(logname, "w")
    back = lambda: subprocess.Popen([b, "--config", f"{d}/be.yaml"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not outage: s = back(); up(p + 1)
    g = subprocess.Popen([b, "--config", f"{d}/gw.yaml"] + ([f"--feature-gates=+{GATE}"] if gate else []), stdout=log, stderr=log); up(p); up(p + 3)
    ok, refused = send(p, sizes, long_spans)
    if outage: time.sleep(10); s = back(); up(p + 1)                         # the backend was down for 22 s
    size = lambda: os.path.getsize(f"{d}/sink.json") if os.path.exists(f"{d}/sink.json") else 0
    last, since, end = -1, time.time(), time.time() + 90
    while time.time() < end:
        time.sleep(1); n = size()
        if n != last: last, since = n, time.time()
        elif time.time() - since > 12: break                                  # longer than the 5 s retry interval
    left, failed, sent = (metric(p + 3, "otelcol_exporter_" + m) for m in ("queue_size", "send_failed_spans", "sent_spans"))
    alive = g.poll() is None; stop(g); stop(s); log.close()
    ids = re.findall(r'"spanId":"([0-9a-f]{16})"', open(f"{d}/sink.json").read()) if size() else []
    got = set(ids); shutil.rmtree(d, ignore_errors=True); txt = open(logname).read()
    keep = [l[:500] for l in txt.splitlines() if re.search(r"gate|dropping data|panic|fatal|\terror\t", l, re.I)]
    open(logname, "w").write("\n".join(keep[:15]) + "\n")
    return dict(version=version, case=name, gate="on" if gate else "off", repeat=rep, accepted=len(ok), refused=refused, arrived=len(ok & got), lost=len(ok - got), arrived_twice=len(ids) - len(got),
                queue_after=left, metric_sent=sent, metric_send_failed=failed, dropping_data_lines=len(re.findall("Dropping data", txt)), gateway_still_running=alive)


def lane(i, v):
    rows = []
    for rep in range(1, REPEATS + 1):
        for case in CASES:
            for gate in (False, True): r = one(v, 21000 + i * 100, case, gate, rep); rows.append(r); print(json.dumps(r), flush=True)
    return rows


with cf.ThreadPoolExecutor(len(VERSIONS)) as ex: rows = [r for x in ex.map(lambda a: lane(*a), enumerate(VERSIONS)) for r in x]
cols = list(rows[0]); open(f"{OUT}/results.tsv", "w").write("\t".join(cols) + "\n" + "".join("\t".join(str(r[c]) for c in cols) + "\n" for r in rows))
s = ["version  case                      gate  lost of accepted (arrived twice), per repeat"]
for v in VERSIONS:
    for c in CASES:
        for g in ("off", "on"): s.append(f"{v}  {c[0]:<25} {g:<4}  " + "   ".join(f"{r['lost']} of {r['accepted']} ({r['arrived_twice']})" for r in rows if (r["version"], r["case"], r["gate"]) == (v, c[0], g)))
open(f"{OUT}/summary.txt", "w").write("\n".join(s) + "\n"); print("\n".join(s))
if any(r["refused"] for r in rows): raise SystemExit("the gateway refused spans: the lab itself is broken")
