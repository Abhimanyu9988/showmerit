#!/usr/bin/env bash
# Does the OpenTelemetry Flink receiver's new flink.job.restarting.time match Flink's own restartingTimeTotal?
# Docker only, no account, about 12 minutes. 1) Which Collector release knows the metric. 2) The same job loses its
# TaskManager three times with a normal stop and once with a kill, with and without Flink's TOTAL_TIME setting.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; rm -rf "$OUT"; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
OTEL=otel/opentelemetry-collector-contrib; VERSIONS="0.165.0 0.166.0 0.167.0"
NET=flink-lab
clean() { docker ps -aq --filter label=flink-lab | xargs -r docker rm -f >/dev/null 2>&1 || true; docker network rm $NET >/dev/null 2>&1 || true; }
trap clean EXIT; clean; docker network create $NET >/dev/null
run() { docker run -d --label flink-lab --network $NET "$@" >/dev/null; }
get() { curl -sf -m 5 "http://localhost:18081$1"; }

cat > "$OUT/collector.yaml" <<'Y'
receivers:
  flink_metrics:
    endpoint: http://flink-jobmanager:8081
    collection_interval: 10s
    metrics:
      flink.job.restarting.time:
        enabled: true
exporters:
  file:
    path: /out/metrics.jsonl
    flush_interval: 1s
service:
  pipelines:
    metrics:
      receivers: [flink_metrics]
      exporters: [file]
Y

echo "== 1. Which release accepts flink.job.restarting.time"
NEWEST=
for v in $VERSIONS; do
  if msg=$(docker run --rm -v "$OUT/collector.yaml:/c.yaml:ro" $OTEL:$v validate --config=/c.yaml 2>&1); then echo "$v accepted"; NEWEST=$v
  else echo "$v refused: $(echo "$msg" | grep -v 'Pull\|Digest\|Status\|Unable\|Waiting\|Verifying\|Download' | tr '\n' ' ' | cut -c1-400)"; fi
done
[ -n "$NEWEST" ] || { echo "no release accepts it"; exit 1; }

tm() { docker run -d --label flink-lab --network $NET --name "$1" -e FLINK_PROPERTIES="jobmanager.rpc.address: flink-jobmanager
taskmanager.numberOfTaskSlots: 2
taskmanager.memory.process.size: 1400m" "$IMAGE" taskmanager >/dev/null; }
arm() {  # name, Flink image, TOTAL_TIME line or nothing
  local name=$1 d="$OUT/$1" k n=1 t0 i before; IMAGE=$2; mkdir -p "$d"; chmod 777 "$d"
  docker ps -aq --filter label=flink-lab | xargs -r docker rm -f >/dev/null
  run --name flink-jobmanager -p 18081:8081 -e FLINK_PROPERTIES="jobmanager.rpc.address: flink-jobmanager
jobmanager.memory.process.size: 1200m
restart-strategy.type: fixed-delay
restart-strategy.fixed-delay.attempts: 1000
restart-strategy.fixed-delay.delay: 5 s${3:+
$3}" "$IMAGE" jobmanager
  tm tm1
  for i in $(seq 1 60); do [ "$(get /overview | jq -r '."slots-total"' 2>/dev/null)" = 2 ] && break; sleep 2; done
  echo "flink $(get /config | jq -r '."flink-version"'), setting: ${3:-none}"
  docker exec flink-jobmanager flink run -d -p 2 /opt/flink/examples/streaming/StateMachineExample.jar >/dev/null 2>&1
  JID=$(get /jobs | jq -r '.jobs[0].id')
  run --name otel --user 0 -v "$OUT/collector.yaml:/c.yaml:ro" -v "$d:/out" $OTEL:$NEWEST --config=/c.yaml
  ( while :; do echo "$(date +%s.%1N) $(get "/jobs/$JID" | jq -r '.state') $(get "/jobs/$JID/metrics?get=restartingTimeTotal,numRestarts" | jq -r '(map({(.id):.value})|add) // {} | "\(.numRestarts // "-") \(.restartingTimeTotal // "absent")"')"; sleep 1; done > "$d/rest.log" 2>/dev/null ) & local W=$!
  running() { for i in $(seq 1 120); do [ "$(get "/jobs/$JID" | jq -r '.state + " " + ([.vertices[]|select(.status=="RUNNING")]|length|tostring)' 2>/dev/null)" = "RUNNING 2" ] && return; sleep 1; done; echo "not RUNNING after 2 minutes"; }
  running; sleep 25
  for k in stop stop stop kill; do
    echo "$n $k $(date +%s.%1N)" >> "$d/losses.txt"
    if [ $k = stop ]; then docker stop "tm$n" >/dev/null; else docker network disconnect -f $NET "tm$n"; docker kill "tm$n" >/dev/null; fi
    n=$((n+1)); tm "tm$n"; sleep 8
    [ $k = stop ] || sleep 50
    running; sleep 30
  done
  echo "end - $(date +%s.%1N)" >> "$d/losses.txt"
  get "/jobs/$JID" | jq -c '{state, timestamps}' > "$d/job.json"
  kill $W 2>/dev/null || true; docker logs otel > "$d/otel.log" 2>&1
  docker logs flink-jobmanager 2>&1 | grep -E "Job .* switched from state" | sed -E 's/ \[.*(switched)/ \1/' | cut -c1-200 > "$d/states.txt" || true
  docker run --rm -v "$d:/out" --entrypoint chmod alpine -R a+r /out 2>/dev/null || true
  python3 analyze.py "$d" | tee "$OUT/$name-result.txt"; cp "$d/states.txt" "$OUT/$name-states.txt"; cp "$d/losses.txt" "$OUT/$name-losses.txt"
}
T='metrics.job.status.enable: [CURRENT_TIME, TOTAL_TIME]'
echo "== 2. Flink 1.20, TOTAL_TIME on";  arm f1-total   flink:1.20-java17 "$T"
echo "== 3. Flink 1.20, default";        arm f1-default flink:1.20-java17 ""
echo "== 4. newest Flink, TOTAL_TIME on"; arm f2-total  flink:java17 "$T"
