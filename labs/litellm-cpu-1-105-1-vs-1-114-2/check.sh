#!/usr/bin/env bash
# LiteLLM proxy: CPU per request on a pinned working baseline (1.105.1, the version issue BerriAI/litellm#59919 compares
# against) and on 1.114.2 (newest release, 19 Dec 2026), under matched conditions on ONE machine:
# same Postgres image, a fresh database per round, one virtual key, the same local stub as the model, the same load
# (25 requests a second, 600 measured after 150 to warm up), rounds interleaved A B B A A B.
# Ordinary use only: start, make a key, send chat requests. Nothing here tries any security bug. Keys are made up per run.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
python3 -m venv /tmp/v && /tmp/v/bin/pip -q install httpx==0.28.1 uvicorn==0.34.0 >/dev/null
(cd "$HERE" && /tmp/v/bin/uvicorn stub:app --host 0.0.0.0 --port 9100 --log-level warning >/tmp/stub.log 2>&1 &)
cat > /tmp/config.yaml <<'C'
model_list:
  - model_name: m
    litellm_params: {model: hosted_vllm/stub, api_base: "http://host.docker.internal:9100/v1", api_key: x, input_cost_per_token: 0.000001, output_cost_per_token: 0.000001}
litellm_settings: {telemetry: false}
C
chmod 644 /tmp/config.yaml
PG=postgres:17-alpine
BASE=""; for t in ghcr.io/berriai/litellm-database:v1.105.1 ghcr.io/berriai/litellm-database:main-v1.105.1 ghcr.io/berriai/litellm:v1.105.1; do
  docker pull -q "$t" >/dev/null 2>&1 && { BASE=$t; break; }; done
NEW=ghcr.io/berriai/litellm:v1.114.2; docker pull -q "$NEW" >/dev/null 2>&1 || NEW=""
docker pull -q $PG >/dev/null
{ echo "baseline ${BASE:-NOT FOUND}"; echo "new ${NEW:-NOT FOUND}"
  for i in $BASE $NEW $PG; do echo "$i $(docker inspect -f '{{index .RepoDigests 0}}' "$i")"; done
  echo "runner $(nproc) cpus, $(free -m | awk '/Mem/{print $2}') MB, $(uname -r), cgroup $(stat -fc %T /sys/fs/cgroup)"; } > "$OUT/setup.txt"
[ -n "$BASE" ] && [ -n "$NEW" ] || { echo "VERDICT: setup, an image is missing" | tee "$OUT/summary.txt"; exit 1; }
MK=sk-lab-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n'); SALT=sk-salt-lab
docker network create lab >/dev/null
R=$OUT/results.tsv; printf 'round\tlabel\tlitellm\tcpu_ms_per_req\tp50_ms\tp95_ms\tfailed\n' > "$R"
ver() { docker exec proxy sh -c 'for p in /app/.venv/bin/python python3 python; do $p -c "import importlib.metadata as m; print(m.version(\"litellm\"))" 2>/dev/null && exit 0; done' | tail -1; }
round=0
for label in base new new base base new; do
  round=$((round+1)); img=$BASE; [ $label = new ] && img=$NEW
  docker rm -f db proxy >/dev/null 2>&1
  docker run -d --name db --network lab -e POSTGRES_USER=llm -e POSTGRES_PASSWORD=llm $PG >/dev/null
  for i in $(seq 1 30); do docker exec db pg_isready -U llm >/dev/null 2>&1 && break; sleep 1; done
  docker run -d --name proxy --network lab --cpus 2 -p 4000:4000 --add-host host.docker.internal:host-gateway \
    -v /tmp/config.yaml:/app/config.yaml:ro -e DATABASE_URL=postgresql://llm:llm@db:5432/llm \
    -e LITELLM_MASTER_KEY="$MK" -e LITELLM_SALT_KEY="$SALT" "$img" --config /app/config.yaml --port 4000 --num_workers 1 >/dev/null
  ok=no; for i in $(seq 1 100); do curl -fsS -m 3 localhost:4000/health/readiness >/dev/null 2>&1 && { ok=yes; break; }; sleep 3; done
  if [ $ok = no ]; then printf '%s\t%s\t%s\tdid not start\t\t\t\n' $round $label "?" >> "$R"; docker logs proxy 2>&1 | tail -40 > "$OUT/start-fail-$round.txt"; continue; fi
  sleep 10
  KEY=$(curl -s -m 30 -H "Authorization: Bearer $MK" -H 'Content-Type: application/json' -d '{"key_alias":"lab"}' localhost:4000/key/generate | python3 -c 'import json,sys;print(json.load(sys.stdin).get("key",""))')
  line=$(/tmp/v/bin/python "$HERE/load.py" "$KEY" 25 600 2>>"$OUT/load-errors.txt")
  printf '%s\t%s\t%s\t%s\n' $round $label "$(ver)" "$line" | tee -a "$R"
done
docker rm -f db proxy >/dev/null 2>&1
python3 - "$R" > "$OUT/summary.txt" <<'P'
import csv, sys, statistics as s
rows=[r for r in csv.DictReader(open(sys.argv[1]), delimiter="\t") if r["cpu_ms_per_req"].replace(".","").isdigit()]
by={l:[float(r["cpu_ms_per_req"]) for r in rows if r["label"]==l] for l in ("base","new")}
fail=sum(int(r["failed"] or 0) for r in rows)
for l,v in by.items(): print(f"{l}: rounds {len(v)}, cpu ms/req {sorted(v)}, median {s.median(v) if v else 'n/a'}")
if len(by["base"])<3 or len(by["new"])<3: print("VERDICT: inconclusive, not every round ran"); sys.exit()
ratio=s.median(by["new"])/s.median(by["base"])
apart = min(by["new"])>max(by["base"]) or max(by["new"])<min(by["base"])
print(f"failed requests: {fail}")
print(f"VERDICT: new/base median ratio {ratio:.2f}; rounds {'do not overlap' if apart else 'overlap'}")
P
cd "$OUT"; sha256sum setup.txt > hashes.txt; date -u +"end %F %T UTC" >> when.txt; cat summary.txt
