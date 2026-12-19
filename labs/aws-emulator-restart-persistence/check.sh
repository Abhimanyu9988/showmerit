#!/usr/bin/env bash
# One command, on your laptop: what AWS Emulator keeps when its container stops, is killed, restarts, idles out or is
# paused, and three ways to have the data again. Needs Docker. No AWS account and no cloud cost: every call goes to the
# emulator inside the container. Results: $OUT/summary.tsv (no timings, so two runs can be compared with diff),
# $OUT/timings.tsv and $OUT/run.log.
set -euo pipefail
cd "$(dirname "$0")"
command -v docker > /dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/local}
rm -rf "$OUT"; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
IMG=emu-restart-lab C=emu-restart V=emu-restart-home J=emu-restart-journal
FULL="s3=101 big=ok sqs=15 ddb=50 o007=paid"
clean() { docker rm -f $C > /dev/null 2>&1 || true; docker volume rm -f $V $J > /dev/null 2>&1 || true; }
trap clean EXIT
clean
printf 'case\tstep\tresult\n' > "$OUT/summary.tsv"
printf 'case\tstep\tseconds\n' > "$OUT/timings.tsv"
rec() { printf '%s\t%s\t%s\n' "$@" >> "$OUT/summary.tsv"; printf '   %-12s %-44s %s\n' "$@"; }
tim() { printf '%s\t%s\t%s\n' "$@" >> "$OUT/timings.tsv"; printf '   %-12s %-44s %s s\n' "$@"; }
now() { date +%s.%N; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }
X() { docker exec -e MODE="${MODE:-emulator}" $C "$@"; }
state() { X bash state.sh 2> /tmp/state.err; sed 's/^/      /' /tmp/state.err >&2; }
firsterr() { grep -m1 . "$1" | sed 's/^aws: \[ERROR\]: //' | cut -c1-300; }

ready() {   # wait until it answers (the emulator's health check, or the proxy's status route)
  for _ in $(seq 1 240); do
    if [ "${MODE:-emulator}" = emupersist ]; then X curl -sf --max-time 5 http://127.0.0.1:4566/__persist/status > /dev/null 2>&1 && return 0
    else X curl -sf --max-time 5 --cacert /root/.aws/emulator/9297/ca.pem https://127.0.0.1:9297/__admin/health > /dev/null 2>&1 && return 0; fi
    sleep 0.25
  done
  echo "not ready"; docker logs $C 2>&1 | tail -40; return 1
}
up() {      # a new container with the given command; the emulator's home folder is on a named volume
  clean; docker volume create $V > /dev/null; docker volume create $J > /dev/null
  docker run -d --name $C -v $V:/root/.aws/emulator -v $J:/journal $IMG "$@" > /dev/null; ready
}
seed() { local t; t=$(now); X bash seed.sh; tim "$1" "${2:-seed}" "$(since "$t")"; }
files() { docker run --rm -v $V:/v $IMG sh -c 'cd /v/9297 2>/dev/null && ls | sort | tr "\n" " "' | sed 's/ $//' | grep . || echo "(none)"; }
hash() { X sh -c "sha256sum /root/.aws/emulator/9297/$1" | cut -c1-16; }

echo "== build the image (Amazon Linux 2023, AWS Emulator from AWS's latest-release link, AWS CLI v2, emupersist)"
t=$(now); docker build -q -t $IMG . > /dev/null; echo "   built in $(since "$t") s"
docker run --rm $IMG aws-emulator -v 2>&1 | tee "$OUT/versions.txt" | sed 's/^/   /'
docker run --rm $IMG aws --version 2>&1 | cut -d' ' -f1 | tee -a "$OUT/versions.txt" | sed 's/^/   /'
{ docker run --rm $IMG emupersist --version; grep -o 'EMUPERSIST_REV=.*' Dockerfile; docker version --format 'docker {{.Server.Version}}'; } | tee -a "$OUT/versions.txt" | sed 's/^/   /'
docker run --rm $IMG aws-emulator --help > "$OUT/emulator-help.txt" 2>&1 || true
echo "   GitHub run: ${GITHUB_RUN_ID:-local} | started $(date -u +%FT%TZ)"

# ---------- what is left after each way of going down ----------
down_and_up() {   # case, how it goes down
  echo; echo "== $1: $2"
  case $1 in
    idle) up aws-emulator -t off --idle-timeout 20 ;;
    *)    up aws-emulator -t off ;;
  esac
  seed "$1"
  rec "$1" "before" "$(state)"
  X sh -c 'rm -rf /tmp/old; cp -r /root/.aws/emulator/9297 /tmp/old'     # what a client that was already running still has
  local ca k; ca=$(hash ca.pem); k=$(hash emulator_credentials)
  case $1 in
    stop)    docker stop -t 30 $C > /dev/null ;;
    kill)    docker kill $C > /dev/null ;;
    idle)    local t; t=$(now); timeout 180 docker wait $C > /dev/null; tim "$1" "last call to exit, --idle-timeout 20" "$(since "$t")" ;;
    pause)   docker pause $C > /dev/null; sleep 60; docker unpause $C > /dev/null ;;
  esac
  if [ "$1" != pause ] && [ "$1" != restart ]; then
    rec "$1" "container exit code" "$(docker inspect -f '{{.State.ExitCode}}' $C)"
    rec "$1" "files left in ~/.aws/emulator/9297" "$(files)"
    docker start $C > /dev/null
  fi
  [ "$1" = restart ] && docker restart -t 30 $C > /dev/null
  ready
  rec "$1" "after" "$(state)"
  rec "$1" "certificate" "$([ "$ca" = "$(hash ca.pem)" ] && echo same || echo new)"
  rec "$1" "access keys" "$([ "$k" = "$(hash emulator_credentials)" ] && echo same || echo new)"
  docker exec -e CREDS=/tmp/old/emulator_credentials $C bash -c '. ./env.sh; aws s3 ls' > /dev/null 2> /tmp/o.err && rec "$1" "client with the old keys" ok || rec "$1" "client with the old keys" "$(firsterr /tmp/o.err)"
  docker exec -e CA=/tmp/old/ca.pem $C bash -c '. ./env.sh; aws s3 ls' > /dev/null 2> /tmp/o.err && rec "$1" "client with the old certificate" ok || rec "$1" "client with the old certificate" "$(firsterr /tmp/o.err)"
}
down_and_up stop    "docker stop (SIGTERM), then docker start, home folder on a volume"
down_and_up kill    "docker kill (SIGKILL), then docker start, home folder on a volume"
down_and_up restart "docker restart, home folder on a volume"
down_and_up idle    "--idle-timeout 20, then docker start"
down_and_up pause   "docker pause for 60 s, then docker unpause"

# ---------- way 1: run the seed script again ----------
echo; echo "== reseed: docker restart, then the same seed script"
up aws-emulator -t off; seed reseed "first seed"; docker restart -t 30 $C > /dev/null; ready
seed reseed "seed again after the restart"; rec reseed "after" "$(state)"

# ---------- way 2: export to files, import after the restart ----------
echo; echo "== export: S3 and DynamoDB to files, docker restart, import"
up aws-emulator -t off; seed export; rec export "before" "$(state)"
t=$(now); X bash export.sh; tim export "export" "$(since "$t")"
docker restart -t 30 $C > /dev/null; ready
t=$(now); X bash import.sh; tim export "import" "$(since "$t")"
rec export "after" "$(state)"

# ---------- way 3: emupersist in front, journal on a volume ----------
echo; echo "== emupersist: record the writes, replay them at the next start"
export MODE=emupersist
jsize() { X sh -c 'stat -c %s /journal/journal.jsonl'; }
up emupersist run --store file:/journal/journal.jsonl -- -t off
seed emupersist; rec emupersist "before" "$(state)"
for how in stop kill; do
  echo "   journal: $(jsize) bytes, $(X sh -c 'grep -c . /journal/journal.jsonl') requests"
  if [ $how = stop ]; then docker stop -t 30 $C > /dev/null; else docker kill $C > /dev/null; fi
  t=$(now); docker start $C > /dev/null; ready; tim emupersist "start and replay after docker $how" "$(since "$t")"
  rec emupersist "after docker $how" "$(state)"
done
# a write made after a replay has to survive too
X bash -c '. ./env.sh; echo late | aws s3 cp - s3://$BUCKET/late.txt --only-show-errors'
docker restart -t 30 $C > /dev/null; ready
rec emupersist "one more object, then docker restart" "$(state)"
rec emupersist "journal requests" "$(X sh -c 'grep -c . /journal/journal.jsonl')"
echo "   journal at the end: $(jsize) bytes" | tee -a "$OUT/versions.txt"
docker logs $C > "$OUT/emupersist.log" 2>&1 || true; tail -c 20000 "$OUT/emupersist.log" > "$OUT/e.tmp"; mv "$OUT/e.tmp" "$OUT/emupersist.log"

echo; echo "== SUMMARY"; column -t -s $'\t' "$OUT/summary.tsv" | cut -c1-260 | sed 's/^/   /'
echo; echo "== TIMINGS"; column -t -s $'\t' "$OUT/timings.tsv" | sed 's/^/   /'
# the run is only valid if the data was complete before every restart
bad=$(awk -F'\t' -v f="$FULL" '$2=="before" && $3!=f' "$OUT/summary.tsv"); [ -z "$bad" ] || { echo "incomplete data before a restart: $bad"; exit 1; }
echo "== done $(date -u +%FT%TZ)"
