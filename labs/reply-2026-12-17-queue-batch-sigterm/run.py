"""For each version and case: start a gateway Collector while its backend is down, send N spans (one per request), stop the
gateway (SIGTERM or SIGKILL), start the backend, start the gateway again on the same queue directory, and compare the span
IDs the gateway had accepted (HTTP 200) with the span IDs that reached the backend."""
import concurrent.futures as cf, http.client, json, os, re, shutil, signal, socket, subprocess, sys, tempfile, threading, time, urllib.request
OUT = sys.argv[1]; VERSIONS = sys.argv[2:]; REPEATS = int(os.environ.get("REPEATS", "3"))
OURS = "sizer: items\n      queue_size: 100000\n"                      # the article's settings
ISSUE = "block_on_overflow: true\n"                                    # the issue's settings: default queue_size 1000 requests
CASES = [  # name, queue settings, batch settings, max_elapsed_time, spans, signal
    ("ours-batch-1500-term", OURS, "      batch:\n        enabled: true\n", None, 1500, "TERM"),
    ("ours-batch-8000-term", OURS, "      batch:\n        enabled: true\n", None, 8000, "TERM"),
    ("ours-nobatch-8000-term", OURS, "", None, 8000, "TERM"),
    ("ours-batch-8000-kill", OURS, "      batch:\n        enabled: true\n", None, 8000, "KILL"),
    ("ours-small-queue-batch-term", ISSUE, "      batch: {flush_timeout: 200ms, min_size: 8192}\n", "0", 8000, "TERM"),
    ("ours-small-queue-nobatch-term", ISSUE, "", "0", 8000, "TERM")]
# The issue's own setup, word for word apart from paths and ports: journald receiver, otlp (gRPC) exporter, default queue_size.
# "big" backends accept gRPC messages up to 64 MiB; the others keep the Collector's default of 4 MiB.
JCASES = [("journald-batch-term", True, "TERM", False), ("journald-batch-term-big", True, "TERM", True), ("journald-batch-kill", True, "KILL", False),
          ("journald-batch-kill-big", True, "KILL", True), ("journald-nobatch-term", False, "TERM", False)]
if os.environ.get("ONLY"): CASES, JCASES = [[c for c in x if re.search(os.environ["ONLY"], c[0])] for x in (CASES, JCASES)]
if os.environ.get("NO_JOURNALD") or not os.path.exists("/dev/log"): JCASES = []; print("no system journal here: journald cases skipped")
JOURNAL = threading.Lock()

def gateway(d, p, queue, batch, elapsed):
    retry = "max_interval: 5s" + (f"\n      max_elapsed_time: {elapsed}" if elapsed else "")
    return f"""extensions:
  file_storage:
    directory: {d}/queue
    create_directory: true
receivers:
  otlp:
    protocols:
      http: {{ endpoint: 127.0.0.1:{p} }}
exporters:
  otlphttp:
    endpoint: http://127.0.0.1:{p+1}
    retry_on_failure:
      {retry}
    sending_queue:
      storage: file_storage
      {queue}{batch}service:
  extensions: [file_storage]
  telemetry:
    metrics:
      readers:
        - pull:
            exporter:
              prometheus: {{ host: 127.0.0.1, port: {p+2} }}
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [otlphttp]
"""
def backend(d, p):
    return f"""receivers:
  otlp:
    protocols:
      http: {{ endpoint: 127.0.0.1:{p+1} }}
exporters:
  file: {{ path: {d}/sink.json }}
service:
  telemetry: {{ metrics: {{ level: none }} }}
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [file]
"""
def jgateway(d, p, batch):
    b = "      batch: {flush_timeout: 200ms, min_size: 8192}\n" if batch else ""
    return f"""receivers:
  journald:
    convert_to_semantic_conventions: true
    start_at: end
    storage: file_storage/queue
exporters:
  otlp:
    endpoint: localhost:{p+1}
    tls: {{insecure: true}}
    retry_on_failure: {{enabled: true, max_elapsed_time: 0}}
    sending_queue:
      enabled: true
      storage: file_storage/queue
      block_on_overflow: true
{b}extensions:
  file_storage/queue: {{directory: {d}/queue, create_directory: true}}
service:
  telemetry: {{metrics: {{level: none}}}}
  extensions: [file_storage/queue]
  pipelines:
    logs: {{receivers: [journald], exporters: [otlp]}}
"""
def jbackend(d, p, big):
    return f"""receivers:
  otlp:
    protocols: {{grpc: {{endpoint: localhost:{p+1}{", max_recv_msg_size_mib: 64" if big else ""}}}}}
exporters:
  file: {{path: {d}/sink.json}}
service:
  telemetry: {{metrics: {{level: none}}}}
  pipelines: {{logs: {{receivers: [otlp], exporters: [file]}}}}
"""
def up(port, t=30):
    end = time.time() + t
    while time.time() < end:
        try: c = http.client.HTTPConnection("127.0.0.1", port, timeout=1); c.connect(); c.close(); return
        except OSError: time.sleep(.1)
    raise SystemExit(f"nothing listening on {port}")
def metric(port, name):
    try: t = urllib.request.urlopen(f"http://127.0.0.1:{port}/metrics", timeout=2).read().decode()
    except OSError: return None
    v = [float(l.rsplit(" ", 1)[1]) for l in t.splitlines() if re.match(name + r"(_total)?(\{| )", l)]
    return int(sum(v)) if v else None
def start(binary, cfg, log): return subprocess.Popen([binary, "--config", cfg], stdout=log, stderr=log)
def send(port, n, stop):
    """One span per request from 40 senders. Returns the span IDs the gateway answered 200 to."""
    ok, lock, it = set(), threading.Lock(), iter(range(1, n + 1))
    def work():
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=120)
        while not stop.is_set():
            with lock: i = next(it, None)
            if i is None: return
            sid = f"{i:016x}"; now = time.time_ns()
            body = json.dumps({"resourceSpans": [{"resource": {"attributes": [{"key": "service.name", "value": {"stringValue": "load"}}]}, "scopeSpans": [{"spans": [{"traceId": f"{i:032x}", "spanId": sid, "name": "s", "kind": 2, "startTimeUnixNano": str(now), "endTimeUnixNano": str(now + 1000), "attributes": [{"key": "pad", "value": {"stringValue": "pad" * 20}}]}]}]}]})
            try:
                c.request("POST", "/v1/traces", body, {"Content-Type": "application/json"}); r = c.getresponse(); r.read()
                if r.status == 200:
                    with lock: ok.add(sid)
            except (OSError, http.client.HTTPException): return
    ts = [threading.Thread(target=work, daemon=True) for _ in range(40)]; [t.start() for t in ts]
    return ok, ts
def sink(d):
    ids = []
    try:
        for line in open(f"{d}/sink.json"):
            try: j = json.loads(line)
            except ValueError: continue
            ids += [s["spanId"] for r in j.get("resourceSpans", []) for ss in r["scopeSpans"] for s in ss["spans"]]
    except FileNotFoundError: pass
    return ids
def one(version, p, case, rep):
    name, queue, batch, elapsed, n, sig = case; b = f".bin/{version}/otelcol-contrib"; d = tempfile.mkdtemp(prefix="qb-")
    open(f"{d}/gw.yaml", "w").write(gateway(d, p, queue, batch, elapsed)); open(f"{d}/be.yaml", "w").write(backend(d, p))
    logname = f"{OUT}/{version}_{name}_{rep}.gateway.log"; log = open(logname, "w")
    g = start(b, f"{d}/gw.yaml", log); up(p); up(p + 2); stop = threading.Event()
    ok, ts = send(p, n, stop); end = time.time() + 12
    while time.time() < end and any(t.is_alive() for t in ts): time.sleep(.2)   # a full queue blocks the senders
    time.sleep(8); qsize = metric(p + 2, "otelcol_exporter_queue_size"); cap = metric(p + 2, "otelcol_exporter_queue_capacity"); before = len(ok)
    t0 = time.time(); stop.set(); g.send_signal(signal.SIGTERM if sig == "TERM" else signal.SIGKILL)
    try: g.wait(60)
    except subprocess.TimeoutExpired: g.kill(); g.wait()
    took = time.time() - t0; [t.join(5) for t in ts]; accepted = set(ok)
    log.write("\n===== RESTART, backend is up =====\n"); log.flush()
    s = start(b, f"{d}/be.yaml", subprocess.DEVNULL); up(p + 1); g = start(b, f"{d}/gw.yaml", log); up(p + 2)
    last, since, end = -1, time.time(), time.time() + 60
    while time.time() < end:
        time.sleep(1); c = len(sink(d))
        if c != last: last, since = c, time.time()
        elif time.time() - since > 12: break
    left = metric(p + 2, "otelcol_exporter_queue_size"); ids = sink(d); got = set(ids)
    for x in (g, s): x.terminate()
    for x in (g, s):
        try: x.wait(30)
        except subprocess.TimeoutExpired: x.kill()
    log.close(); shutil.rmtree(d, ignore_errors=True)
    txt = open(logname).read(); cutlog = re.sub(r"(?m)^(.{600}).*$", r"\1", txt); open(logname, "w").write(cutlog[:12000])
    return dict(version=version, case=name, repeat=rep, accepted=len(accepted), accepted_before_stop=before, queue_at_stop=qsize, queue_capacity=cap, stop=sig, stop_seconds=round(took, 1), arrived=len(accepted & got), lost=len(accepted - got), duplicates=len(ids) - len(got), queue_left=left, dropping_lines=len(re.findall(r"(?i)dropping data", txt)))
def jone(version, p, case, rep):
    """The issue's steps: backend down, 8,000 tagged journal entries, wait 10 s, stop, start the backend, start again."""
    name, batch, sig, big = case; b = f".bin/{version}/otelcol-contrib"; d = tempfile.mkdtemp(prefix="qj-"); n = 8000
    tag = f"QB{version.replace('.', '')}{name.replace('-', '')}{rep}"
    open(f"{d}/gw.yaml", "w").write(jgateway(d, p, batch)); open(f"{d}/be.yaml", "w").write(jbackend(d, p, big))
    logname = f"{OUT}/{version}_{name}_{rep}.gateway.log"; log = open(logname, "w")
    def tags():
        ids = []
        try:
            for line in open(f"{d}/sink.json"):
                try: j = json.loads(line)
                except ValueError: continue
                for r in j.get("resourceLogs", []):
                    for sl in r["scopeLogs"]:
                        for rec in sl["logRecords"]: ids += re.findall(tag + r"-(\d+) ", json.dumps(rec))[:1]   # once per record
        except FileNotFoundError: pass
        return ids
    g = start(b, f"{d}/gw.yaml", log); time.sleep(6)
    c = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); c.connect("/dev/log")
    for i in range(1, n + 1): c.sendall(f'<6>repro: {tag}-{i} {"pad"*20}'.encode())
    time.sleep(10); size = sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(f"{d}/queue") for f in fs)
    t0 = time.time(); g.send_signal(signal.SIGTERM if sig == "TERM" else signal.SIGKILL)
    try: g.wait(60)
    except subprocess.TimeoutExpired: g.kill(); g.wait()
    took = time.time() - t0; log.write("\n===== RESTART, backend is up =====\n"); log.flush()
    s = start(b, f"{d}/be.yaml", subprocess.DEVNULL); up(p + 1); g = start(b, f"{d}/gw.yaml", log)
    last, since, end = -1, time.time(), time.time() + 60
    while time.time() < end:
        time.sleep(1); k = len(tags())
        if k != last: last, since = k, time.time()
        elif time.time() - since > 12: break
    ids = tags(); got = set(ids)
    for x in (g, s): x.terminate()
    for x in (g, s):
        try: x.wait(30)
        except subprocess.TimeoutExpired: x.kill()
    log.close(); shutil.rmtree(d, ignore_errors=True)
    in_journal = len(set(re.findall(tag + r"-(\d+) ", subprocess.run(["journalctl", "--since", "-5min", "-o", "cat", "--no-pager"], capture_output=True, text=True).stdout)))
    txt = open(logname).read()
    keep = [re.sub(r'"resource": \{[^}]*\}, ', "", l)[:900] for l in txt.splitlines() if "=====" in l or ("grpc_log" not in l and "will retry" not in l.lower() and re.search(r"\t(error|warn)\t|queue|dispatch|shutdown|drop", l, re.I))]
    open(logname, "w").write("\n".join(keep[:60]) + "\n")
    large = len(re.findall(r"larger than max", txt))
    return dict(version=version, case=name, repeat=rep, accepted=in_journal, accepted_before_stop=in_journal, queue_at_stop=f"{size} bytes on disk", queue_capacity=1000, stop=sig, stop_seconds=round(took, 1), arrived=len(got), lost=in_journal - len(got), duplicates=len(ids) - len(got), queue_left=f"{large} too-large errors", dropping_lines=len(re.findall(r"(?i)dropping data", txt)))
def lane(i, v):
    rows = []
    def otlp():
        for rep in range(1, REPEATS + 1):
            for case in CASES: r = one(v, 21000 + i * 100, case, rep); rows.append(r); print(json.dumps(r), flush=True)
    def journald():
        with JOURNAL:      # one version at a time reads the journal
            for rep in range(1, REPEATS + 1):
                for case in JCASES: r = jone(v, 22000 + i * 100, case, rep); rows.append(r); print(json.dumps(r), flush=True)
    for part in ((otlp, journald) if i % 2 else (journald, otlp)): part()
    return rows
with cf.ThreadPoolExecutor(len(VERSIONS)) as ex: rows = [r for x in ex.map(lambda a: lane(*a), enumerate(VERSIONS)) for r in x]
cols = list(rows[0]); open(f"{OUT}/results.tsv", "w").write("\t".join(cols) + "\n" + "".join("\t".join(str(r[c]) for c in cols) + "\n" for r in rows))
s = ["version  case                           lost of accepted, per repeat"]
for v in VERSIONS:
    for c in CASES + JCASES: s.append(f"{v}  {c[0]:<30} " + "   ".join(f"{r['lost']} of {r['accepted']}" for r in rows if r["version"] == v and r["case"] == c[0]))
open(f"{OUT}/summary.txt", "w").write("\n".join(s) + "\n"); print("\n".join(s))
if any(r["accepted"] < 100 for r in rows): raise SystemExit("a case accepted almost nothing: the lab itself is broken")
