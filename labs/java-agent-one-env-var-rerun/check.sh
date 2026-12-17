#!/usr/bin/env bash
# Reruns the "one environment variable" article on Docker: no cloud, no Splunk, no keys. It takes the app, the images
# and the load script from the article's own lab. The only thing that changes between cases is JAVA_TOOL_OPTIONS.
#   1. What arrives at a plain OpenTelemetry Collector: spans in each request and every metric name.
#   2. What it costs: request time and resident memory, two rounds.
#   3. Startup time with no CPU limit, 1 CPU and half a CPU, three starts each.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
SRC=../opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/k8s
VERSIONS="2.33.1 2.34.0"
COLLECTOR=otel/opentelemetry-collector-contrib:0.167.0
W=$(mktemp -d); mkdir -p "$W/src" "$W/lab" "$W/init" "$W/load" "$W/col"; chmod 777 "$W/col"; chmod 755 "$W"
NET=onevar
trap 'docker rm -f orders inventory postgres collector load >/dev/null 2>&1 || true; docker network rm $NET >/dev/null 2>&1 || true' EXIT
fail() { echo "CHECK FAILED: $*"; docker logs orders 2>&1 | tail -20 || true; exit 1; }

python3 - "$SRC" "$W" <<'PY'
import re, sys
src, w = sys.argv[1:]
def block(path, key):
    m = re.search(rf"^  {re.escape(key)}: \|\n((?:    .*\n|\n)+)", open(f"{src}/{path}").read(), re.M)
    return "\n".join(line[4:] for line in m[1].splitlines()) + "\n"
for path, key, out in [("00-build.yaml", "pom.xml", "src/pom.xml"), ("00-build.yaml", "App.java", "src/App.java"),
                       ("10-app.yaml", "init.sql", "init/init.sql"), ("20-load.yaml", "load.py", "load/load.py")]:
    open(f"{w}/{out}", "w").write(block(path, key))
PY
IMAGE=$(grep -m1 -oE 'maven:[^ ]+' $SRC/10-app.yaml)
PY_IMAGE=$(grep -m1 -oE 'python:[^ ]+' $SRC/20-load.yaml)
PG_IMAGE=$(grep -m1 -oE 'postgres:[^ ]+' $SRC/10-app.yaml)
echo "images: $IMAGE, $PG_IMAGE, $COLLECTOR"; echo "runner: $(nproc) CPUs, $(free -m | awk '/Mem:/{print $2}') MiB"

echo "== Agents and jar"
for v in $VERSIONS; do
  curl -fsSL --retry 5 -o "$W/lab/agent-$v.jar" "https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/download/v$v/opentelemetry-javaagent.jar"
  echo "agent $v sha256 $(sha256sum "$W/lab/agent-$v.jar" | cut -d' ' -f1)"
done
docker run --rm -v "$W/src:/src:ro" -v "$W/lab:/lab" "$IMAGE" sh -c '
  set -e; mkdir -p /w/src/main/java/lab; cp /src/pom.xml /w/; cp /src/App.java /w/src/main/java/lab/; cd /w
  mvn -q -B -DskipTests package || { sleep 30; mvn -q -B -U -DskipTests package; }
  cp target/app.jar /lab/app.jar'
JAR=$(sha256sum "$W/lab/app.jar" | cut -d' ' -f1); echo "jar sha256 $JAR"
docker network create $NET >/dev/null
docker run -d --name postgres --network $NET -e POSTGRES_PASSWORD=lab -v "$W/init:/docker-entrypoint-initdb.d:ro" "$PG_IMAGE" >/dev/null
for i in $(seq 1 60); do docker exec postgres psql -h 127.0.0.1 -U postgres -tAc 'select count(*) from stock' 2>/dev/null | grep -qx 100 && break; sleep 1; done
for i in "$PY_IMAGE" "$COLLECTOR"; do docker pull -q "$i" >/dev/null; done

options() {   # service, version: the article's value, with the local Collector as the endpoint
  [ "$2" = none ] || echo "-javaagent:/lab/agent-$2.jar -Dotel.service.name=$1 -Dotel.exporter.otlp.endpoint=http://collector:4318 -Dotel.resource.attributes=deployment.environment=lab,deployment.environment.name=lab -Dotel.logs.exporter=none"
}
start() {   # service, version, extra docker flags
  local s=$1 v=$2 o; shift 2; o=$(options "$s" "$v")
  local env=(); [ -z "$o" ] || env=(-e "JAVA_TOOL_OPTIONS=$o")
  docker run -d --name "$s" --network $NET --memory 1g "$@" -v "$W/lab:/lab:ro" --entrypoint java \
    -e SPRING_DATASOURCE_URL=jdbc:postgresql://postgres:5432/postgres -e SPRING_DATASOURCE_USERNAME=postgres \
    -e SPRING_DATASOURCE_PASSWORD=lab -e INVENTORY_URL=http://inventory:8080 "${env[@]}" \
    "$IMAGE" -Xms256m -Xmx256m -jar /lab/app.jar >/dev/null
}
ready() {   # seconds from JVM start to a started app, from Spring Boot's own log line
  local i l
  for i in $(seq 1 360); do
    l=$(docker logs "$1" 2>&1 | grep -oE 'process running for [0-9.]+' | tail -1 || true)
    [ -n "$l" ] && { echo "${l##* }"; return; }
    sleep 0.5
  done
  return 1
}
collector() {
  docker rm -f collector >/dev/null 2>&1 || true; rm -f "$W/col/telemetry.jsonl"
  docker run -d --name collector --user "$(id -u)" --network $NET -v "$PWD/collector.yaml:/etc/otelcol-contrib/config.yaml:ro" -v "$W/col:/out" "$COLLECTOR" >/dev/null
}

echo "== 1 and 2. Same jar, same image, same load: 90 s at about 20 requests a second, first 30 s left out"
printf 'round\tagent\trequests\terrors\tp50_ms\tp95_ms\torders_rss_kb\tinventory_rss_kb\tjar_unchanged\n' > "$OUT/cost.tsv"
for order in "1 none 2.33.1 2.34.0" "2 2.34.0 2.33.1 none"; do
  set -- $order; round=$1; shift
  for v in "$@"; do
    collector; start inventory "$v"; start orders "$v"
    ready inventory >/dev/null || fail "inventory didn't start"; ready orders >/dev/null || fail "orders didn't start"
    r=$(docker run --rm --name load --network $NET -v "$W/load:/load:ro" -e SECONDS_TOTAL=90 -e SECONDS_WARM=30 "$PY_IMAGE" python /load/load.py) || fail "load: $r"
    g() { grep -oE "$1=[0-9.]+" <<<"$r" | head -1 | cut -d= -f2; }
    rss() { docker exec "$1" grep VmRSS /proc/1/status | awk '{print $2}'; }
    same=no; [ "$(docker exec orders sha256sum /lab/app.jar | cut -d' ' -f1)" = "$JAR" ] && same=yes
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$round" "$v" "$(g requests)" "$(g errors)" "$(g p50_ms)" "$(g p95_ms)" "$(rss orders)" "$(rss inventory)" "$same" | tee -a "$OUT/cost.tsv"
    if [ "$v" != none ]; then
      docker logs orders 2>&1 | grep -m1 'opentelemetry-javaagent - version' || true
      docker logs orders 2>&1 | grep -iE 'ERROR|WARN' | head -5 | cut -c1-250 || true
      docker stop -t 20 orders inventory >/dev/null   # a normal stop, so the last spans and metrics are sent
      sleep 2; docker stop collector >/dev/null
      python3 read_telemetry.py "$W/col/telemetry.jsonl" > "$OUT/telemetry-$v-round$round.txt"
    else
      docker stop collector >/dev/null
      echo "without the agent the Collector received $( [ -f "$W/col/telemetry.jsonl" ] && wc -c < "$W/col/telemetry.jsonl" || echo 0) bytes"
    fi
    docker rm -f orders inventory >/dev/null
  done
done
for v in $VERSIONS; do echo "----- what arrived, agent $v, round 1"; cat "$OUT/telemetry-$v-round1.txt"; done

echo "== 3. Startup of one service on its own"
collector
printf 'cpus\tagent\tstart\tseconds\n' > "$OUT/startup.tsv"
for n in 1 2 3; do for cpus in all 1 0.5; do for v in none $VERSIONS; do
  flags=(); [ "$cpus" = all ] || flags=(--cpus "$cpus")
  start orders "$v" "${flags[@]}"; t=$(ready orders) || fail "no start at $cpus CPU, agent $v"
  printf '%s\t%s\t%s\t%s\n' "$cpus" "$v" "$n" "$t" | tee -a "$OUT/startup.tsv"
  docker rm -f orders >/dev/null
done; done; done

python3 - "$OUT" <<'PY' | tee "$OUT/summary.txt"
import csv, statistics as st, sys, re
out = sys.argv[1]
s = list(csv.DictReader(open(f"{out}/startup.tsv"), delimiter="\t"))
c = list(csv.DictReader(open(f"{out}/cost.tsv"), delimiter="\t"))
print("median startup, seconds")
for cpus in ("all", "1", "0.5"):
    print(f"  cpus={cpus}", *[f"{v}={st.median(float(r['seconds']) for r in s if r['cpus']==cpus and r['agent']==v):.2f}" for v in ("none", "2.33.1", "2.34.0")])
print("errors in all rounds:", sum(int(r["errors"]) for r in c), "| jar unchanged:", all(r["jar_unchanged"] == "yes" for r in c))
for v in ("2.33.1", "2.34.0"):
    for svc in ("orders", "inventory"):
        d = [(int(next(r for r in c if r["round"] == n and r["agent"] == v)[f"{svc}_rss_kb"]) - int(next(r for r in c if r["round"] == n and r["agent"] == "none")[f"{svc}_rss_kb"])) / 1024 for n in "12"]
        print(f"  agent {v}: {svc} memory added, MiB, round 1 and 2:", *[f"{x:.1f}" for x in d])
    for n in "12":
        t = open(f"{out}/telemetry-{v}-round{n}.txt").read()
        print(f"  agent {v} round {n}:", re.search(r"spans per request.*", t)[0], "|", re.search(r"metric names: \d+", t)[0])
PY
echo "CHECK PASSED"
