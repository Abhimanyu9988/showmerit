import json, os, re, subprocess, sys, time, urllib.parse, urllib.request
OUT = os.path.abspath(sys.argv[1]); D = os.path.abspath(".work/vs/deployment")
CFG = f"{D}/config/otelcollector/config.yml"
ORIG = subprocess.check_output(["git", "-C", D, "show", "HEAD:deployment/config/otelcollector/config.yml"], text=True)
TG = "ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:v0.167.0"
EXP = ["otlp_http/vmetrics", "otlp_http/vlogs", "otlp_http/vtraces"]
SVC = "otelcol victoriametrics victorialogs victoriatraces vmstack shipping quote flagd traffic".split()
# only adds the Collector's own metrics page, so the queue can be read
open(f"{D}/extra.yml", "w").write("service:\n  telemetry:\n    metrics:\n      readers: [ { pull: { exporter: { prometheus: { host: 0.0.0.0, port: 8888 } } } } ]\n")
open(f"{D}/extra-compose.yml", "w").write('services:\n  otelcol:\n    command: [ "--config=/etc/otelcol/config.yml", "--config=/etc/otelcol/extra.yml" ]\n    volumes: [ "./extra.yml:/etc/otelcol/extra.yml" ]\n')
COMPOSE = ["docker", "compose", "-p", "vs"] + sum([["-f", f"{D}/{f}"] for f in ("otel-single-node.yml", "otel-demo-mini.yml", "extra-compose.yml")], [])

def sh(*a, ok=False):
    r = subprocess.run(a, text=True, capture_output=True)
    if r.returncode and not ok: print(r.stdout, r.stderr); raise SystemExit(f"failed: {' '.join(a)}")
    return r.stdout + r.stderr

def config(case):
    if case == "batch": return ORIG
    q = "batch: { enabled: true }" if case == "moved" else "sizer: items, queue_size: 100000, batch: { enabled: true }"
    t = re.sub(r"processors:\n\s+batch:[^\n]*\n\n?", "", ORIG, count=1)
    t = t.replace("processors: [ batch ], ", "")
    t, n = re.subn(r"(otlp_http/\w+: \{ )", r"\1sending_queue: { " + q + " }, ", t)
    assert n == 3 and "processors" not in t, t
    return t

def get(url, data=None):
    try: return urllib.request.urlopen(url, data=data, timeout=5).read().decode()
    except Exception as e: return ""

def ip(): return sh("docker", "inspect", "-f", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", "vs-otelcol-1").strip()

def own():
    """the Collector's own counters, per exporter"""
    r = {}
    for l in get(f"http://{IP}:8888/metrics").splitlines():
        m = re.match(r'(otelcol_(?:exporter|receiver)_\w+?)(?:_total)?\{(.*)\} (\S+)$', l)
        if not m or not re.search(r"queue_size|queue_capacity|sent_|send_failed|enqueue_failed|accepted_|refused_|receiver_failed", m[1]): continue
        who = re.search(r'(?:exporter|receiver)="([^"]+)"', m[2])
        k = (who[1] if who else "?", m[1].replace("otelcol_", ""))
        r[k] = r.get(k, 0) + float(m[3])
    return r

def logsql(port, q):
    t = get(f"http://localhost:{port}/select/logsql/query", urllib.parse.urlencode({"query": q}).encode())
    try: return json.loads(t.splitlines()[0])
    except Exception: return {"raw": t[:200]}

def arrived():
    r = {}
    for s in ("shipping", "quote"):
        t = get("http://localhost:8428/api/v1/query?" + urllib.parse.urlencode({"query": 'count(last_over_time({"service.name"="%s"}[10m]))' % s}))
        try: r[f"metrics series {s}"] = int(json.loads(t)["data"]["result"][0]["value"][1])
        except Exception: r[f"metrics series {s}"] = 0
        r[f"logs {s}"] = int(logsql(9428, '_time:20m {"service.name"="%s"} | stats count() n' % s).get("n", 0))
        r[f"spans {s}"] = int(logsql(10428, '_time:20m {"resource_attr:service.name"="%s"} | stats count() n' % s).get("n", 0))
    return r

def watch(seconds, peak, cap):
    end = time.time() + seconds
    while time.time() < end:
        for (w, k), v in own().items():
            if k == "exporter_queue_size": peak[w] = max(peak.get(w, 0), v)
            if k == "exporter_queue_capacity": cap[w] = v
        time.sleep(1)

def drained(limit=150):
    end = time.time() + limit; t0 = time.time(); calm = 0
    while time.time() < end:
        calm = calm + 1 if all(v == 0 for (w, k), v in own().items() if k == "exporter_queue_size") else 0
        if calm >= 4: return round(time.time() - t0)
        time.sleep(1)
    return None

summary = []
for case in ("batch", "moved", "sized"):
    print("=" * 10, case, flush=True)
    sh(*COMPOSE, "down", "-v", ok=True)
    open(CFG, "w").write(config(case)); open(f"{OUT}/{case}-config.yml", "w").write(config(case))
    sh(*COMPOSE, "up", "-d", *SVC)
    if case == "batch":
        v = sh("docker", "run", "--rm", "otel/opentelemetry-collector-contrib:latest", "--version")
        d = sh("docker", "image", "inspect", "-f", "{{index .RepoDigests 0}}", "otel/opentelemetry-collector-contrib:latest")
        open(f"{OUT}/versions.txt", "a").write("collector `latest`: " + v + d)
    else:
        open(f"{OUT}/{case}.diff", "w").write(sh("git", "-C", D, "diff", "--", "config/otelcollector/config.yml"))
    time.sleep(5); IP = ip(); R = {"case": case}
    for _ in range(60):
        if own(): break
        time.sleep(2)
    time.sleep(75)
    R["1 demo arrives"] = arrived()
    # their demo's own traffic, entry point off for 60 s
    b = own(); peak, cap = {}, {}
    sh(*COMPOSE, "stop", "vmstack"); watch(60, peak, cap); sh(*COMPOSE, "start", "vmstack")
    R["2 demo, 60 s off: queue peak"] = peak; R["2 queue capacity"] = cap; R["2 drained after s"] = drained()
    a = own(); bad = lambda x, y: {f"{w} {k}": y[w, k] - x.get((w, k), 0) for (w, k) in y if re.search("failed|refused", k) and y[w, k] != x.get((w, k), 0)}
    R["2 failed or refused"] = bad(b, a)
    # about 60 single-span requests a second for 50 s, entry point off from 10 s to 40 s
    b = own(); name = f"load-{case}"; peak, cap = {}, {}
    p = subprocess.Popen(["docker", "run", "--rm", "--network", "vs_default", TG, "traces", "--otlp-http", "--otlp-endpoint=otelcol:4318", "--otlp-insecure",
        "--batch=false", "--workers=4", "--rate=15", "--duration=50s", f"--service={name}", "--allow-export-failures"], stdout=open(f"{OUT}/{case}-telemetrygen.log", "w"), stderr=subprocess.STDOUT)
    watch(10, peak, cap); sh(*COMPOSE, "stop", "vmstack"); watch(30, peak, cap); sh(*COMPOSE, "start", "vmstack")
    p.wait(timeout=240); R["3 drained after s"] = drained()
    # a request waiting for its next retry (up to 30 s apart) isn't in queue_size, so wait until the count stands still for 75 s
    t0 = time.time(); last, since = None, time.time()
    while time.time() - since < 75 and time.time() - t0 < 240:
        n = logsql(10428, '_time:20m {"resource_attr:service.name"="%s"} | stats count() n' % name).get("n")
        if n != last: last, since = n, time.time()
        time.sleep(3)
    R["3 last span arrived after s"] = round(since - t0)
    a = own()
    log = open(f"{OUT}/{case}-telemetrygen.log").read()
    R["3 load, 30 s off: traces queue peak"] = peak.get("otlp_http/vtraces"); R["3 traces queue capacity"] = cap.get("otlp_http/vtraces")
    R["3 failed or refused"] = bad(b, a)
    R["3 traces the app made (2 spans each)"] = sum(int(x) for x in re.findall(r'"traces": (\d+)', log)) or log[-400:]
    R["3 spans in VictoriaTraces"] = logsql(10428, '_time:20m {"resource_attr:service.name"="%s"} | stats count() n, count_uniq(span_id) uniq' % name)
    clog = sh("docker", "logs", "vs-otelcol-1"); open(f"{OUT}/{case}-collector.log", "w").write(clog[:15000])
    R["4 deprecation warning lines"] = len([l for l in clog.splitlines() if "deprecated" in l.lower() and "batch" in l.lower()])
    R["4 other warnings at start"] = sorted({l.split("\t", 1)[1][:230] for l in clog.splitlines()[:40] if "\twarn\t" in l and "\t" in l})
    R["5 all at the end"] = arrived()
    summary.append(R); print(json.dumps(R, indent=1), flush=True)
json.dump(summary, open(f"{OUT}/00-summary.json", "w"), indent=1)
sh(*COMPOSE, "down", "-v", ok=True)
