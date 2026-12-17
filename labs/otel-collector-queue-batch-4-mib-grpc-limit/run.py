"""For each Collector version and case: start a gateway Collector while its backend is down, send 12,000 spans, then either
restart the gateway or leave it running, start the backend, and compare the span IDs the gateway answered 200 to with the
span IDs that reached the backend."""
import concurrent.futures as cf, http.client, json, os, re, shutil, signal, socket, subprocess, sys, tempfile, time, urllib.request

OUT, VERSIONS, REPEATS = sys.argv[1], sys.argv[2:], int(os.environ.get("REPEATS", "2"))
REQUESTS, PER_REQUEST, PER_SECOND = 120, 100, 10          # 12,000 spans in 12 s
SQL = ("SELECT o.id, o.total, c.name FROM orders o JOIN customers c ON c.id = o.customer_id WHERE o.region = 'eu' " * 10)[:900]
ON = "batch:\n        enabled: true\n"
ITEMS = "batch:\n        min_size: 1000\n        max_size: 2000\n"
BYTES = "batch:\n        sizer: bytes\n        min_size: 1000000\n        max_size: 3000000\n"
CASES = [  # name, exporter, queue on disk, batch settings, restart the gateway, backend gRPC limit in MiB (None = default, 4)
    ("grpc-batch-restart", "otlp", True, ON, True, None),
    ("grpc-batch-no-restart", "otlp", True, ON, False, None),
    ("grpc-batch-memory-no-restart", "otlp", False, ON, False, None),
    ("grpc-max-items-restart", "otlp", True, ITEMS, True, None),
    ("grpc-max-items-no-restart", "otlp", True, ITEMS, False, None),
    ("grpc-max-bytes-restart", "otlp", True, BYTES, True, None),
    ("grpc-max-bytes-no-restart", "otlp", True, BYTES, False, None),
    ("grpc-batch-restart-backend-64-mib", "otlp", True, ON, True, 64),
    ("grpc-no-batch-restart", "otlp", True, "", True, None),
    ("http-batch-restart", "otlphttp", True, ON, True, None)]     # our article's own settings


def gateway(d, p, exporter, disk, batch):
    end = f"http://127.0.0.1:{p+2}" if exporter == "otlphttp" else f"127.0.0.1:{p+1}\n    tls:\n      insecure: true"
    ext = f"extensions:\n  file_storage:\n    directory: {d}/queue\n    create_directory: true\n" if disk else ""
    return f"""{ext}receivers:
  otlp:
    protocols:
      http:
        endpoint: 127.0.0.1:{p}
exporters:
  {exporter}:
    endpoint: {end}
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
      exporters: [{exporter}]
"""


def backend(d, p, limit):
    lim = f"\n        max_recv_msg_size_mib: {limit}" if limit else ""
    return f"""receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 127.0.0.1:{p+1}{lim}
      http:
        endpoint: 127.0.0.1:{p+2}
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


def send(port):
    ok, c, t0 = set(), http.client.HTTPConnection("127.0.0.1", port, timeout=60), time.time()
    for r in range(REQUESTS):
        time.sleep(max(0, t0 + r / PER_SECOND - time.time())); now = time.time_ns()
        ids = [f"{r * PER_REQUEST + i + 1:016x}" for i in range(PER_REQUEST)]
        spans = [{"traceId": s * 2, "spanId": s, "name": "SELECT orders", "kind": 3, "startTimeUnixNano": str(now), "endTimeUnixNano": str(now + 1000000),
                  "attributes": [{"key": "db.system.name", "value": {"stringValue": "postgresql"}}, {"key": "db.query.text", "value": {"stringValue": SQL}}]} for s in ids]
        body = json.dumps({"resourceSpans": [{"resource": {"attributes": [{"key": "service.name", "value": {"stringValue": "orders"}}]}, "scopeSpans": [{"spans": spans}]}]})
        c.request("POST", "/v1/traces", body, {"Content-Type": "application/json"}); a = c.getresponse(); a.read()
        if a.status == 200: ok.update(ids)
    return ok


def sink(d):
    ids = []
    try:
        for line in open(f"{d}/sink.json"): ids += re.findall(r'"spanId":"([0-9a-f]{16})"', line)
    except FileNotFoundError: pass
    return ids


def stop(x):
    x.send_signal(signal.SIGTERM)
    try: x.wait(60)
    except subprocess.TimeoutExpired: x.kill(); x.wait()


def one(version, p, case, rep):
    name, exporter, disk, batch, restart, limit = case; b = f".bin/{version}/otelcol-contrib"; d = tempfile.mkdtemp(prefix="q4-")
    open(f"{d}/gw.yaml", "w").write(gateway(d, p, exporter, disk, batch)); open(f"{d}/be.yaml", "w").write(backend(d, p, limit))
    if rep == 1 and version == VERSIONS[0]: open(f"{OUT}/config_{name}.yaml", "w").write(gateway("/tmp/lab", 4318, exporter, disk, batch))
    logname = f"{OUT}/log_{version}_{name}_{rep}.txt"; log = open(logname, "w")
    run = lambda cfg, out: subprocess.Popen([b, "--config", f"{d}/{cfg}"], stdout=out, stderr=out)
    g = run("gw.yaml", log); up(p); up(p + 3)
    ok = send(p); time.sleep(10)                                            # the backend has been down for 22 s now
    queued = metric(p + 3, "otelcol_exporter_queue_size")
    if restart: stop(g); log.write("===== GATEWAY RESTARTED =====\n"); log.flush()
    s = run("be.yaml", subprocess.DEVNULL); up(p + 1); up(p + 2); log.write("===== BACKEND IS UP =====\n"); log.flush()
    if restart: g = run("gw.yaml", log); up(p + 3)
    last, since, end = -1, time.time(), time.time() + 90
    while time.time() < end:
        time.sleep(1); n = len(sink(d))
        if n != last: last, since = n, time.time()
        elif time.time() - since > 15: break                                # longer than the 5 s retry interval
    left, failed, sent = (metric(p + 3, "otelcol_exporter_" + m) for m in ("queue_size", "send_failed_spans", "sent_spans"))
    ids = sink(d); got = set(ids); stop(g); stop(s); log.close(); shutil.rmtree(d, ignore_errors=True)
    txt = open(logname).read()
    keep = [l[:700] for l in txt.splitlines() if "=====" in l or re.search(r"larger than|dropping data|too large|items left", l, re.I)]
    open(logname, "w").write("\n".join(keep[:25]) + "\n")
    return dict(version=version, case=name, repeat=rep, accepted=len(ok), arrived=len(ok & got), lost=len(ok - got), duplicates=len(ids) - len(got), queue_before=queued, queue_after=left,
                metric_sent=sent, metric_send_failed=failed, too_large_errors=len(re.findall(r"Dropping data.*larger than max", txt)),
                dropped_items="+".join(re.findall(r'Dropping data.*?"dropped_items": (\d+)', txt)) or "0")


def only_max_size(version):
    """What a reader gets who adds max_size and nothing else."""
    d = tempfile.mkdtemp(); open(f"{d}/c.yaml", "w").write(gateway(d, 4318, "otlp", True, "batch:\n        max_size: 2000\n"))
    r = subprocess.run([f".bin/{version}/otelcol-contrib", "validate", "--config", f"{d}/c.yaml"], capture_output=True, text=True)
    shutil.rmtree(d, ignore_errors=True); return f"{version}: validate exit {r.returncode}\n{(r.stdout + r.stderr).strip()[:900]}\n"


def lane(i, v):
    rows = []
    for rep in range(1, REPEATS + 1):
        for case in CASES: r = one(v, 21000 + i * 100, case, rep); rows.append(r); print(json.dumps(r), flush=True)
    return rows


open(f"{OUT}/only-max-size.txt", "w").write("\n".join(only_max_size(v) for v in VERSIONS)); print(open(f"{OUT}/only-max-size.txt").read())
with cf.ThreadPoolExecutor(len(VERSIONS)) as ex: rows = [r for x in ex.map(lambda a: lane(*a), enumerate(VERSIONS)) for r in x]
cols = list(rows[0]); open(f"{OUT}/results.tsv", "w").write("\t".join(cols) + "\n" + "".join("\t".join(str(r[c]) for c in cols) + "\n" for r in rows))
s = ["version  case                                lost of accepted, per repeat"]
for v in VERSIONS:
    for c in CASES: s.append(f"{v}  {c[0]:<35} " + "   ".join(f"{r['lost']} of {r['accepted']}" for r in rows if r["version"] == v and r["case"] == c[0]))
open(f"{OUT}/summary.txt", "w").write("\n".join(s) + "\n"); print("\n".join(s))
if any(r["accepted"] != REQUESTS * PER_REQUEST for r in rows): raise SystemExit("the gateway refused spans: the lab itself is broken")
