#!/usr/bin/env bash
# Runs inside one image: every library in every case, then two servers that receive a presigned query themselves.
set -uo pipefail
V=$1
export OTEL_EXPORTER_OTLP_ENDPOINT=http://otelcol:4318 OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
export OTEL_TRACES_EXPORTER=otlp OTEL_METRICS_EXPORTER=none OTEL_LOGS_EXPORTER=none OTEL_BSP_SCHEDULE_DELAY=300
export OTEL_SEMCONV_STABILITY_OPT_IN=http/dup   # writes the old and the new attribute names
pip list --disable-pip-version-check 2>/dev/null | grep -iE '^(opentelemetry|requests |httpx |urllib3 |aiohttp |boto3 |flask |gunicorn |fastapi |uvicorn )' | sed "s/^/PKG $V /"
for lib in requests httpx urllib urllib3 urllib3-retries aiohttp; do for c in ok denied refused dns slow; do
  OTEL_SERVICE_NAME="$V/$lib/$c" opentelemetry-instrument python client.py $lib $c 2>&1 | sed "s/^/$V /"
done; done
Q=$(python client.py url ok)
OTEL_SERVICE_NAME="$V/flask-gunicorn/server" opentelemetry-instrument gunicorn -w 1 -b 127.0.0.1:8001 wsgi_app:app >/tmp/w.log 2>&1 &
OTEL_SERVICE_NAME="$V/fastapi-uvicorn/server" opentelemetry-instrument uvicorn --port 8002 asgi_app:app >/tmp/a.log 2>&1 &
for p in 8001 8002; do python - "$p" "$Q" <<'P'
import sys, time, urllib.request
port, q = sys.argv[1:]
for i in range(60):
    try:
        print("RESULT server", port, urllib.request.urlopen(f"http://127.0.0.1:{port}/receipts/101.json?{q}", timeout=2).status); break
    except OSError: time.sleep(.5)
else: print("RESULT server", port, "NO ANSWER")
P
done
sleep 3; kill %1 %2; wait; for f in /tmp/w.log /tmp/a.log; do tail -n 3 $f; done
