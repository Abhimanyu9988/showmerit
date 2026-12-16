#!/usr/bin/env bash
# A Flink job that throws on every row: job state, numRestarts and the exception history, read every 5 s for 20 minutes.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
IMAGE=flink:1.20.4; SECONDS_TO_WATCH=${SECONDS_TO_WATCH:-1200}; API=http://localhost:8081
PROPS='jobmanager.rpc.address: jobmanager
restart-strategy: exponential-delay
restart-strategy.exponential-delay.max-backoff: 2 min
taskmanager.numberOfTaskSlots: 2
parallelism.default: 2'
cleanup() { docker rm -f jobmanager taskmanager >/dev/null 2>&1 || true; docker network rm reply >/dev/null 2>&1 || true; }
trap cleanup EXIT; cleanup
docker network create reply >/dev/null
docker run -d --name jobmanager --network reply -p 8081:8081 -e "FLINK_PROPERTIES=$PROPS" "$IMAGE" jobmanager >/dev/null
docker run -d --name taskmanager --network reply -e "FLINK_PROPERTIES=$PROPS" "$IMAGE" taskmanager >/dev/null
for i in $(seq 1 60); do [ "$(curl -fs $API/overview | jq -r '."slots-total"' 2>/dev/null)" = 2 ] && break; sleep 2; done
curl -fs $API/overview | jq -c '{version:."flink-version",slots:."slots-total"}' | tee "$OUT/flink.json"
cat > /tmp/job.sql <<'S'
CREATE TABLE src (v STRING) WITH ('connector'='datagen','rows-per-second'='2');
CREATE TABLE dst (n INT) WITH ('connector'='blackhole');
INSERT INTO dst SELECT CAST(v AS INT) FROM src;
S
docker cp /tmp/job.sql jobmanager:/tmp/job.sql
docker exec jobmanager ./bin/sql-client.sh -f /tmp/job.sql > "$OUT/submit.log" 2>&1
JID=$(curl -fs $API/jobs | jq -r '.jobs[0].id'); echo "job $JID"
curl -fs $API/jobmanager/config | jq -r '.[]|select(.key|test("restart-strategy|exception-history|checkpointing"))|"\(.key)=\(.value)"' | tee "$OUT/config.txt"
echo -e "t\tstate\tnumRestarts\thistory_entries\ttruncated" > "$OUT/samples.tsv"
t0=$(date +%s)
while [ $(( $(date +%s) - t0 )) -lt "$SECONDS_TO_WATCH" ]; do
  s=$(curl -fs "$API/jobs/$JID" | jq -r .state)
  n=$(curl -fs "$API/jobs/$JID/metrics?get=numRestarts" | jq -r '.[0].value // "na"')
  e=$(curl -fs "$API/jobs/$JID/exceptions?maxExceptions=1000" | jq -r '[(.exceptionHistory.entries|length),.exceptionHistory.truncated]|@tsv')
  echo -e "$(( $(date +%s) - t0 ))\t$s\t$n\t$e" >> "$OUT/samples.tsv"; sleep 5
done
curl -fs "$API/jobs/$JID/exceptions?maxExceptions=1000" | jq '[.exceptionHistory.entries[]|{timestamp,exceptionName,concurrent:(.concurrentExceptions|length),root:([.stacktrace|split("\n")[]|select(startswith("Caused by"))]|last)}]' > "$OUT/history.json"
{
  echo "samples by state:"; tail -n +2 "$OUT/samples.tsv" | cut -f2 | sort | uniq -c
  echo "first sample of each (numRestarts, history entries):"; tail -n +2 "$OUT/samples.tsv" | awk -F'\t' '!s[$3" "$4]++{print "t="$1"s numRestarts="$3" history="$4" truncated="$5" state="$2}'
  echo "last sample:"; tail -1 "$OUT/samples.tsv"
  echo "highest numRestarts: $(tail -n +2 "$OUT/samples.tsv" | cut -f3 | grep -v na | sort -n | tail -1); highest history entries: $(tail -n +2 "$OUT/samples.tsv" | cut -f4 | sort -n | tail -1)"
  echo "newest root cause: $(jq -r '.[0].root' "$OUT/history.json" | cut -c1-160)"
} | tee "$OUT/summary.txt"
