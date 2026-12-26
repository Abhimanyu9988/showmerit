#!/usr/bin/env bash
# Follows Prometheus' "Getting started" guide (https://prometheus.io/docs/prometheus/latest/getting_started/) word for
# word, in order, on a plain GitHub runner (Ubuntu, linux-amd64). No Docker, no cloud account, no secrets, no sign-up.
# Source read: guide-as-read/getting_started.md (docs/getting_started.md, blob bbb42ab, the same on prometheus/prometheus
# main e358251 of 25 Dec 2026 and on release-3.17, 11 Dec 2026; read 26 Dec 2026; the live "latest" page said the same).
# Every command and file comes out of the page's own code blocks (blocks.py). Anything marked [ours] is not in the guide:
# where to download, running "separate terminals" in the background, waits, how we restart, and asking the HTTP API
# what the page asks you to look at in the browser (Execute in the expression browser = /api/v1/query).
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in curl python3 tar sha256sum; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done
B=$(mktemp -d); python3 blocks.py guide-as-read/getting_started.md "$B"
[ "$(ls "$B" | wc -l)" = 12 ] || { echo "LAB INCOMPLETE: the page has other code blocks than the 12 we mapped"; exit 1; }
grep -q 'tar xvfz prometheus' "$B/00.bash" && grep -q 'rule_files' "$B/11.yaml" && grep -q "job_name:       'node'" "$B/08.yaml" || { echo "LAB INCOMPLETE: blocks moved"; exit 1; }

note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
P=http://localhost:9090
q() { curl -s -m 10 --get "$P/api/v1/query" --data-urlencode "query=$1"; }
H="python3 $HERE/helpers.py"
summ() { local f; f=$(mktemp); cat > "$f"; $H summ "$f" "${1:-3}"; }
wait_up() { for i in $(seq 1 60); do curl -s -m 2 "$P/-/ready" | grep -q Ready && return 0; sleep 1; done; return 1; }
start_prom() { cd "$PDIR"; bash "$B/02.bash" > "$OUT/prometheus-$1.log" 2>&1 & PID=$!; cd "$WORK"; wait_up; }   # [ours] in the background
stop_prom() { kill -s SIGTERM "$(ppid_of $PID)"; for i in $(seq 1 60); do kill -0 $PID 2>/dev/null || break; sleep 1; done; wait $PID; }
# The bash block runs ./prometheus as a child of bash; signal the prometheus process itself, as the page says (its PID).
ppid_of() { pgrep -P "$1" -x prometheus || echo "$1"; }

echo "## the machine"; uname -a; . /etc/os-release; echo "$PRETTY_NAME"; nproc; uname -m
{ echo "os: $PRETTY_NAME"; echo "arch: $(uname -m)"; echo "cpus: $(nproc)"; } > "$OUT/versions.txt"
echo "[ours] anything already on 8080-8082 or 9090:"; ss -ltnp 2>/dev/null | grep -E ':(808[0-2]|9090)\b' || echo none
WORK=$(mktemp -d); cd "$WORK"

echo; echo "######## step 1: Download the latest release (linux-amd64) from https://prometheus.io/download, extract"
curl -sL -m 60 https://prometheus.io/download/ > "$OUT/download-page.html"; echo "download page: $(wc -c < "$OUT/download-page.html") bytes"
pick() { python3 - "$OUT/download-page.html" "$1" <<'PY'
import re, sys, html
t = open(sys.argv[1]).read(); name = sys.argv[2]
for m in re.finditer(r'href="(https://github\.com/prometheus/%s/releases/download/[^"]+linux-amd64\.tar\.gz)"' % name, t):
    url = html.unescape(m.group(1)); rest = t[m.end():m.end()+3000]
    sha = re.search(r'\b([0-9a-f]{64})\b', rest)
    if "-rc." in url: continue
    print(url, sha.group(1) if sha else "none"); break
PY
}
grep -oE 'https://github\.com/prometheus/(prometheus|node_exporter)/releases/download/[^"]+linux-amd64\.tar\.gz' "$OUT/download-page.html" | awk '!s[$0]++' > "$OUT/download-links.txt"; echo "linux-amd64 links on the page:"; cat "$OUT/download-links.txt"
latest() { curl -sI -m 30 "https://github.com/prometheus/$1/releases/latest" | awk 'tolower($1)=="location:"{print $2}' | tr -d '\r' | sed 's#/tag/v#/download/v#'; }   # [ours] fallback only
read PURL PSHA < <(pick prometheus); if [ -z "${PURL:-}" ]; then L=$(latest prometheus); v=${L##*/v}; PURL="$L/prometheus-$v.linux-amd64.tar.gz"; PSHA=none; echo "[ours] NO LINK FOUND on the download page, fallback to GitHub latest: $PURL"; fi; echo "[ours] first linux-amd64 link on the page: $PURL (sha256 on the page: $PSHA)"
curl -sSLO -m 300 "$PURL"; RCD=$?; F=$(basename "$PURL")
GOT=$(sha256sum "$F" | cut -d' ' -f1); [ "$GOT" = "$PSHA" ] && SHAOK="matches the page" || SHAOK="DIFFERS from the page ($GOT)"
echo "sha256 $SHAOK"
cat "$B/00.bash"; ( set -e; source "$B/00.bash" > /tmp/tar.out; pwd > /tmp/pdir ); RC=$?; PDIR=$(cat /tmp/pdir 2>/dev/null)
tail -5 /tmp/tar.out; echo "now in: $PDIR"; ls "$PDIR"
PV=$("$PDIR/prometheus" --version 2>&1 | head -1); echo "$PV"; echo "prometheus: $PV ($F)" >> "$OUT/versions.txt"
note 1 "download + $(tr '\n' ';' < "$B/00.bash")" $RC 'download the latest release, extract, cd into it' "download exit $RCD, sha256 $SHAOK; tar+cd exit $RC; dir $(basename "$PDIR"); $PV"

echo; echo "######## step 2: Save the configuration as prometheus.yml"
cp "$B/01.yaml" "$PDIR/prometheus.yml"; cat "$PDIR/prometheus.yml"
CHK=$("$PDIR/promtool" check config "$PDIR/prometheus.yml" 2>&1 | tr '\n' ' '); echo "[ours] promtool: $CHK"
note 2 'save prometheus.yml (block 2)' 0 'a basic configuration that scrapes Prometheus itself' "[ours] promtool check config: $CHK"

echo; echo "######## step 3: Start Prometheus"
cat "$B/02.bash"; T=$(date +%s); start_prom 1; UP=$?; READY=$(( $(date +%s)-T )); PPID_=$(ppid_of $PID)
sleep 3   # "Give it a couple of seconds"
ROOT=$(curl -s -m 5 -o /dev/null -w '%{http_code} -> %{url_effective}' -L $P); M=$(curl -s -m 5 $P/metrics)
HAS3=$(grep -c '^prometheus_target_interval_length_seconds' <<<"$M"); echo "after a couple of seconds: $HAS3 lines of prometheus_target_interval_length_seconds in /metrics"
# [ours] since run 51906251712 (both attempts asked within 15 s and got nothing): watch when the metric first shows, up to 90 s
T1=""; T2=""; for i in $(seq 1 90); do
  [ -z "$T1" ] && curl -s -m 2 $P/metrics | grep -q '^prometheus_target_interval_length_seconds{' && T1=$(( $(date +%s)-T ))
  [ -z "$T2" ] && [ "$(q prometheus_target_interval_length_seconds | summ 0 | cut -d' ' -f1)" != 0 ] && T2=$(( $(date +%s)-T ))
  [ -n "$T1" ] && [ -n "$T2" ] && break; sleep 1; done
M=$(curl -s -m 5 $P/metrics); grep '^prometheus_target_interval_length_seconds' <<<"$M" | head -12 > "$OUT/metrics-interval.txt"; cat "$OUT/metrics-interval.txt"
HAS="$HAS3 after ~4 s; first in /metrics after ${T1:-more than 90} s, first answer to the query after ${T2:-more than 90} s; then $(grep -c '^prometheus_target_interval_length_seconds' <<<"$M")"
grep -iE 'level=(warn|error)|Server is ready|TSDB started' "$OUT/prometheus-1.log" | cut -c1-250
note 3 "$(tail -1 "$B/02.bash")" $([ $UP = 0 ] && echo 0 || echo 1) 'Prometheus starts; status page at localhost:9090; metrics at localhost:9090/metrics' "ready after ${READY} s; localhost:9090 gives $ROOT; /metrics has $(wc -l <<<"$M") lines, $HAS lines of prometheus_target_interval_length_seconds"

echo; echo "######## step 4: expression browser at /query, first expression"
QP=$(curl -s -m 5 -o /tmp/qp.html -w '%{http_code}' $P/query); echo "/query: HTTP $QP, $(wc -c < /tmp/qp.html) bytes, title: $(grep -o '<title>[^<]*' /tmp/qp.html | head -1)"
E=$(cat "$B/03.text"); echo "\$ $E"; R=$(q "$E"); echo "$R" > "$OUT/q-interval.json"; S=$(summ 10 <<<"$R"); echo "$S"
LBL=$($H labels "$OUT/q-interval.json")
note 4 "$E" 0 'a number of different time series, labels for latency percentiles and target group intervals' "/query HTTP $QP; $(cut -d'|' -f1 <<<"$S"); label names $LBL; $S"

E=$(cat "$B/04.text"); echo "\$ $E"; S=$(q "$E" | summ 5); echo "$S"
note 5 "$E" 0 'only the 99th percentile' "$S"
E=$(cat "$B/05.text"); echo "\$ $E"; S=$(q "$E" | summ 5); echo "$S"
note 6 "$E" 0 'the number of returned time series' "$S"

echo; echo "######## step 7: graph rate(prometheus_tsdb_head_chunks_created_total[1m])"
E=$(cat "$B/06.text"); echo "\$ $E"; sleep 30   # [ours] since run 51906251712: give the 1m window time, as a reader would
NOW=$(date +%s); R=$(curl -s -m 10 --get "$P/api/v1/query_range" --data-urlencode "query=$E" --data-urlencode "start=$((NOW-120))" --data-urlencode "end=$NOW" --data-urlencode step=5)
S=$(summ 3 <<<"$R"); echo "$S"
note 7 "$E" 0 'a graph of the per-second rate of chunks being created' "[ours] query_range last 2 min, step 5s: $S"

echo; echo "######## step 8: Start up some sample targets (Node Exporter)"
read NURL NSHA < <(pick node_exporter); if [ -z "${NURL:-}" ]; then L=$(latest node_exporter); v=${L##*/v}; NURL="$L/node_exporter-$v.linux-amd64.tar.gz"; NSHA=none; echo "[ours] NO LINK FOUND on the download page, fallback to GitHub latest: $NURL"; fi; echo "[ours] Node Exporter from the same download page: $NURL (sha256 on the page: $NSHA)"
curl -sSLO -m 300 "$NURL"; NF=$(basename "$NURL"); [ "$(sha256sum "$NF" | cut -d' ' -f1)" = "$NSHA" ] && NSOK="matches the page" || NSOK="DIFFERS from the page"
head -2 "$B/07.bash" > /tmp/ne-unpack.sh; cat /tmp/ne-unpack.sh
( set -e; source /tmp/ne-unpack.sh > /tmp/ne-tar.out; pwd > /tmp/nedir ); RC=$?; NEDIR=$(cat /tmp/nedir 2>/dev/null)
NV=$("$NEDIR/node_exporter" --version 2>&1 | head -1); echo "$NV"; echo "node_exporter: $NV ($NF)" >> "$OUT/versions.txt"
NEPIDS=""; n=0
while read -r line; do case "$line" in ./node_exporter*) n=$((n+1)); echo "\$ $line   [ours: in the background, not a separate terminal]"
  ( cd "$NEDIR" && exec bash -c "$line" ) > "$OUT/node_exporter-$n.log" 2>&1 & NEPIDS="$NEPIDS $!";; esac; done < "$B/07.bash"
sleep 3; NE=""
for p in 8080 8081 8082; do c=$(curl -s -m 5 http://localhost:$p/metrics | grep -c '^node_cpu_seconds_total'); NE="$NE localhost:$p/metrics node_cpu_seconds_total lines=$c;"; done; echo "$NE"
note 8 "$(tr '\n' ';' < "$B/07.bash" | tr -s ';')" $RC 'example targets listening on localhost:8080, 8081 and 8082 /metrics' "sha256 $NSOK; $NV; unpack exit $RC;$NE"

echo; echo "######## step 9: add the job 'node' to scrape_configs, restart Prometheus"
tail -n +2 "$B/08.yaml" >> "$PDIR/prometheus.yml"   # [ours] the job item goes under the existing scrape_configs: list
cat "$PDIR/prometheus.yml"; CHK=$("$PDIR/promtool" check config "$PDIR/prometheus.yml" 2>&1 | tr '\n' ' '); echo "[ours] promtool: $CHK"
stop_prom; echo "[ours] stopped with SIGTERM, exit $?"; start_prom 2; sleep 12   # [ours] two scrapes at 5s
curl -s -m 10 $P/api/v1/targets > "$OUT/targets.json"
TG=$($H targets "$OUT/targets.json")
echo "$TG"; TP=$(curl -s -m 5 -o /dev/null -w '%{http_code}' $P/targets)
R=$(q node_cpu_seconds_total); echo "$R" > "$OUT/q-node-cpu.json"; S=$(summ 2 <<<"$R"); echo "$S"
PER=$($H percpu "$OUT/q-node-cpu.json")
EX=$($H example "$OUT/q-node-cpu.json")
curl -s -m 10 $P/api/v1/label/__name__/values > "$OUT/names.json"; NAMES=$($H names "$OUT/names.json")
echo "$PER"; echo "$EX"; echo "[ours] metric names (what Explore metrics lists): $NAMES"
note 9 'add job node, restart; /targets; node_cpu_seconds_total' 0 'three node endpoints UP, 8080/8081 group=production, 8082 group=canary; one series per CPU and mode per instance, e.g. cpu=0,group=production,instance=localhost:8080,job=node,mode=idle' "/targets HTTP $TP; $TG $PER; $EX; $NAMES metric names"

echo; echo "######## step 10: recording rule"
E=$(cat "$B/09.text"); echo "\$ $E"; S=$(q "$E" | summ 2); echo "$S"
note 10 "$E" 0 'try graphing this expression' "$S"
cp "$B/10.yaml" "$PDIR/prometheus.rules.yml"; cp "$B/11.yaml" "$PDIR/prometheus.yml"
cat "$PDIR/prometheus.rules.yml"; CHK=$(cd "$PDIR" && ./promtool check config prometheus.yml 2>&1 | tr '\n' ' '); echo "[ours] promtool: $CHK"
stop_prom; echo "[ours] stopped with SIGTERM, exit $?"; start_prom 3
T=$(date +%s); RULE=""
for i in $(seq 1 90); do R=$(q job_instance_mode:node_cpu_seconds:avg_rate5m); S=$(summ 2 <<<"$R"); case "$S" in 0\ series*|NOT*|status*) sleep 2;; *) RULE=1; break;; esac; done
echo "$R" > "$OUT/q-rule.json"; echo "after $(( $(date +%s)-T )) s: $S"
curl -s -m 10 $P/api/v1/rules > "$OUT/rules.json"; RG=$($H rules "$OUT/rules.json")
echo "rules: $RG"
note 11 'save prometheus.rules.yml + the new prometheus.yml, restart, query job_instance_mode:node_cpu_seconds:avg_rate5m' 0 'a new time series with that name is available' "[ours] promtool: $CHK; rule $RG; after $(( $(date +%s)-T )) s: $S"

echo; echo "######## step 12: Reloading configuration: kill -s SIGHUP <PID>"
PPID_=$(ppid_of $PID); echo "\$ kill -s SIGHUP $PPID_"; before=$(q prometheus_config_last_reload_success_timestamp_seconds | summ 1)
kill -s SIGHUP $PPID_; RC=$?; sleep 7   # [ours] wait past one 5s self-scrape
after=$(q prometheus_config_last_reload_success_timestamp_seconds | summ 1); ok=$(q prometheus_config_last_reload_successful | summ 1)
LOGR="$(grep -c 'Completed loading of configuration' "$OUT/prometheus-3.log") 'Completed loading' lines in this process (1 = start only, 2 = start + reload); last: $(grep -E 'Completed loading of configuration' "$OUT/prometheus-3.log" | tail -1 | cut -c1-120)"
alive=$(kill -0 $PPID_ 2>/dev/null && echo yes || echo no)
note 12 "kill -s SIGHUP <PID>" $RC 'configuration reloaded without restarting the process' "still running: $alive; reload timestamp before: $before; after: $after; successful: $ok; log: $LOGR"

echo; echo "######## step 13: Shutting down gracefully: kill -s SIGTERM <PID>, then SIGINT"
PPID_=$(ppid_of $PID); echo "\$ kill -s SIGTERM $PPID_"; kill -s SIGTERM $PPID_
for i in $(seq 1 60); do kill -0 $PID 2>/dev/null || break; sleep 1; done; wait $PID; RC1=$?
L1=$(tail -3 "$OUT/prometheus-3.log" | cut -c1-160 | tr '\n' ' ')
start_prom 4; PPID_=$(ppid_of $PID); echo "\$ kill -s SIGINT $PPID_"; kill -s SIGINT $PPID_
for i in $(seq 1 60); do kill -0 $PID 2>/dev/null || break; sleep 1; done; wait $PID; RC2=$?
L2=$(tail -3 "$OUT/prometheus-4.log" | cut -c1-160 | tr '\n' ' '); W=$(grep -ciE 'level=(warn|error)' "$OUT/prometheus-4.log")
note 13 'kill -s SIGTERM <PID>; kill -s SIGINT <PID>' "$RC1/$RC2" 'a clean shutdown' "SIGTERM exit $RC1, last log: $L1 || restarted on the same data, $W warn/error lines; SIGINT exit $RC2, last log: $L2"

kill $NEPIDS 2>/dev/null
echo; echo "## warnings and errors Prometheus logged"; grep -hiE 'level=(warn|error)' "$OUT"/prometheus-*.log | cut -c1-250 | head -30
echo; echo "## summary"; column -t -s $'\t' "$OUT/steps.tsv" | cut -c1-500
cat "$OUT/versions.txt"
