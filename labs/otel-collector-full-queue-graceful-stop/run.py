"""For each Collector version and case: start a gateway Collector while its backend is down, send spans until its queue on disk is
full, stop the gateway (SIGTERM), start the backend, start the gateway again, and compare the span IDs the gateway
answered 200 to with the span IDs that reached the backend."""
import concurrent.futures as cf, http.client, json, os, re, shutil, signal, socket, subprocess, sys, tempfile, threading, time, urllib.request

OUT, VERSIONS, REPEATS = sys.argv[1], sys.argv[2:], int(os.environ.get("REPEATS", "2"))
SMALL = "sending_queue:\n      storage: file_storage\n      queue_size: 1000\n      block_on_overflow: true\n"      # 1,000 requests, the default size
LARGE = "sending_queue:\n      storage: file_storage\n      sizer: items\n      queue_size: 100000\n"                # our article's queue: 100,000 spans
SHORT = "      batch:\n        flush_timeout: 200ms\n        min_size: 8192\n"                                        # the batch block of issue 16705
ON = "      batch:\n        enabled: true\n"                                                                         # our article's
BYTES = "      batch:\n        sizer: bytes\n        min_size: 1000000\n        max_size: 3000000\n"                 # our article's, for gRPC
SQL = ("SELECT o.id, o.total, c.name FROM orders o JOIN customers c ON c.id = o.customer_id WHERE o.region = 'eu' " * 10)[:900]
# The first four send 1,000 requests in 10 s: that fills the queue without blocking a sender, and most requests are still unread in it
# when the gateway stops. The article's cases send until the gateway refuses.
CASES = [  # name, exporter, queue and batch settings, (requests, spans per request, requests per second or 0, extra text per span), backend gRPC limit in MiB (None = default, 4)
    ("small-grpc-batch", "otlp", SMALL + SHORT, (1000, 8, 100, ""), None),          # about 1.5 MB in the queue
    ("small-grpc-no-batch", "otlp", SMALL, (1000, 8, 100, ""), None),
    ("8-mb-grpc-batch", "otlp", SMALL + SHORT, (1000, 8, 100, SQL), None),          # about 8 MB in the queue
    ("8-mb-grpc-batch-backend-64-mib", "otlp", SMALL + SHORT, (1000, 8, 100, SQL), 64),
    ("article-http-batch", "otlphttp", LARGE + ON, (1200, 100, 0, ""), None),
    ("article-http-no-batch", "otlphttp", LARGE, (1200, 100, 0, ""), None),
    ("article-grpc-max-bytes", "otlp", LARGE + BYTES, (1200, 100, 0, ""), None)]
SENDERS = 20


def gateway(d, p, exporter, queue):
    end = f"http://127.0.0.1:{p+2}" if exporter == "otlphttp" else f"127.0.0.1:{p+1}\n    tls:\n      insecure: true"
    return f"""extensions:
  file_storage:
    directory: {d}/queue
    create_directory: true
receivers:
  otlp:
    protocols:
      http:
        endpoint: 127.0.0.1:{p}
exporters:
  {exporter}:
    endpoint: {end}
    retry_on_failure:
      max_interval: 5s
      max_elapsed_time: 0
    {queue.rstrip()}
service:
  extensions: [file_storage]
  telemetry:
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


def up(port, t=60):
    end = time.time() + t
    while time.time() < end:
        try: socket.create_connection(("127.0.0.1", port), 1).close(); return
        except OSError: time.sleep(.1)
    raise SystemExit(f"nothing listens on {port}")


def metric(port, name):
    try: t = urllib.request.urlopen(f"http://127.0.0.1:{port}/metrics", timeout=3).read().decode()
    except OSError: return None
    v = [float(l.rsplit(" ", 1)[1]) for l in t.splitlines() if re.match(name + r"(__\w+__)?(_total)?(\{| )", l)]
    return int(sum(v)) if v else None


class Load:
    """20 senders. A request counts as accepted only when the gateway answers 200. Nothing is sent twice."""
    def __init__(self, port, requests, per, rate, text):
        self.port, self.todo, self.per, self.rate, self.text, self.t0 = port, list(range(requests))[::-1], per, rate, text, time.time()
        self.ok, self.refused, self.unanswered, self.lock, self.halt = set(), 0, 0, threading.Lock(), False
        self.threads = [threading.Thread(target=self.work, daemon=True) for _ in range(SENDERS)]
        for t in self.threads: t.start()

    def work(self):
        c = None
        while not self.halt:
            with self.lock:
                if not self.todo: return
                r = self.todo.pop()
            if self.rate: time.sleep(max(0, self.t0 + r / self.rate - time.time()))
            now = time.time_ns(); ids = [f"{r * self.per + i + 1:016x}" for i in range(self.per)]
            spans = [{"traceId": s * 2, "spanId": s, "name": "GET /orders", "kind": 2, "startTimeUnixNano": str(now), "endTimeUnixNano": str(now + 1000000),
                      **({"attributes": [{"key": "db.query.text", "value": {"stringValue": self.text}}]} if self.text else {})} for s in ids]
            body = json.dumps({"resourceSpans": [{"resource": {"attributes": [{"key": "service.name", "value": {"stringValue": "orders"}}]}, "scopeSpans": [{"spans": spans}]}]})
            try:
                c = c or http.client.HTTPConnection("127.0.0.1", self.port, timeout=120)
                c.request("POST", "/v1/traces", body, {"Content-Type": "application/json"}); a = c.getresponse(); a.read()
                with self.lock:
                    if a.status == 200: self.ok.update(ids)
                    else: self.refused += 1
            except (OSError, http.client.HTTPException):
                c = None
                with self.lock: self.unanswered += 1


def sink(d):
    ids = []
    try:
        for line in open(f"{d}/sink.json"): ids += re.findall(r'"spanId":"([0-9a-f]{16})"', line)
    except FileNotFoundError: pass
    return ids


def one(version, p, case, rep):
    name, exporter, queue, load_is, limit = case; b = f".bin/{version}/otelcol-contrib"; d = tempfile.mkdtemp(prefix="fq-")
    open(f"{d}/gw.yaml", "w").write(gateway(d, p, exporter, queue)); open(f"{d}/be.yaml", "w").write(backend(d, p, limit))
    if rep == 1 and version == VERSIONS[0]: open(f"{OUT}/config_{name}.yaml", "w").write(gateway("/tmp/lab", 4318, exporter, queue))
    logname = f"{OUT}/log_{version}_{name}_{rep}.txt"; log = open(logname, "w")
    run = lambda cfg, out: subprocess.Popen([b, "--config", f"{d}/{cfg}"], stdout=out, stderr=out)
    g = run("gw.yaml", log); up(p); up(p + 3)
    load = Load(p, *load_is); last, same, end = -1, 0, time.time() + 90
    while time.time() < end and same < 5:                                   # wait until the queue hasn't moved for 5 s
        time.sleep(1); n = len(load.ok); same = same + 1 if n == last else 0; last = n
    queued, cap, before = metric(p + 3, "otelcol_exporter_queue_size"), metric(p + 3, "otelcol_exporter_queue_capacity"), len(load.ok)
    load.halt = True; t = time.time()
    g.send_signal(signal.SIGTERM)
    try: g.wait(90); took = round(time.time() - t, 1)
    except subprocess.TimeoutExpired: g.kill(); g.wait(); took = "over 90"
    for x in load.threads: x.join(130)
    ok = set(load.ok); log.write("===== GATEWAY STOPPED =====\n"); log.flush()
    s = run("be.yaml", subprocess.DEVNULL); up(p + 1); up(p + 2); log.write("===== BACKEND IS UP, GATEWAY STARTS AGAIN =====\n"); log.flush()
    g = run("gw.yaml", log); up(p + 3)
    last, since, end = -1, time.time(), time.time() + 120
    while time.time() < end:
        time.sleep(1); n = len(sink(d))
        if n != last: last, since = n, time.time()
        elif time.time() - since > 15: break                                # longer than the 5 s retry interval
    left = metric(p + 3, "otelcol_exporter_queue_size"); ids = sink(d); got = set(ids)
    for x in (g, s):
        x.terminate()
        try: x.wait(60)
        except subprocess.TimeoutExpired: x.kill(); x.wait()
    log.close(); shutil.rmtree(d, ignore_errors=True); txt = open(logname).read()
    q = re.search(r'"readIndex": (\d+), "writeIndex": (\d+)', txt.split("GATEWAY STOPPED")[1])
    keep = [l[:600] for l in txt.splitlines() if "=====" in l or re.search(r"larger than|dropping data|items left|queue metadata|queue is full|shutdown|moved items", l, re.I)]
    open(logname, "w").write("\n".join(keep[:30]) + "\n")
    return dict(version=version, case=name, repeat=rep, accepted=len(ok), accepted_before_stop=before, refused_requests=load.refused, unanswered_requests=load.unanswered, queue_size=queued, queue_capacity=cap,
                stop_seconds=took, unread_at_stop=int(q[2]) - int(q[1]) if q else None, requests_on_disk=int(q[2]) if q else None, arrived=len(ok & got), lost=len(ok - got), arrived_not_accepted=len(got - ok), arrived_twice=len(ids) - len(got), queue_after=left,
                too_large_errors=len(re.findall(r"larger than max", txt)))


def lane(i, v):
    rows = []
    for rep in range(1, REPEATS + 1):
        for case in CASES: r = one(v, 21000 + i * 100, case, rep); rows.append(r); print(json.dumps(r), flush=True)
    return rows


with cf.ThreadPoolExecutor(len(VERSIONS)) as ex: rows = [r for x in ex.map(lambda a: lane(*a), enumerate(VERSIONS)) for r in x]
cols = list(rows[0]); open(f"{OUT}/results.tsv", "w").write("\t".join(cols) + "\n" + "".join("\t".join(str(r[c]) for c in cols) + "\n" for r in rows))
s = ["version  case                           lost of accepted, per repeat"]
for v in VERSIONS:
    for c in CASES: s.append(f"{v}  {c[0]:<30} " + "   ".join(f"{r['lost']} of {r['accepted']}" for r in rows if r["version"] == v and r["case"] == c[0]))
open(f"{OUT}/summary.txt", "w").write("\n".join(s) + "\n"); print("\n".join(s))
bad = [r for r in rows if not r["queue_size"] or r["queue_size"] < .9 * r["queue_capacity"]]
if bad: raise SystemExit(f"the queue wasn't full in {len(bad)} tries, so they don't answer the question")
