#!/usr/bin/env bash
# Can Meta's Muse Glimmer 1.5 (30B) run on a 16 GB computer without a graphics card, and how fast?
# Downloads three sizes of the model one after the other, starts each in llama.cpp on the CPU only, asks the same
# question and writes down llama.cpp's own timings and the memory used. Needs Docker, curl, jq, python3, 20 GB of disk.
set -uo pipefail
cd "$(dirname "$0")"
OUT="${OUT:-evidence/local}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
exec > >(tee "$OUT/run.log") 2>&1
IMAGE="${IMAGE:-ghcr.io/ggml-org/llama.cpp:server}"
REPO="${REPO:-unsloth/Muse-Glimmer-1.5-30B-GGUF}"
QUANTS="${QUANTS:-UD-IQ2_XXS UD-Q3_K_XL UD-Q4_K_XL}"
MAXWAIT="${MAXWAIT:-240}"          # seconds one answer may take
CTX="${CTX:-4096}"
W="${WORK:-$(mktemp -d)}"; mkdir -p "$W"
trap 'docker rm -f glimmer >/dev/null 2>&1; rm -rf "$W"' EXIT

echo "== the machine, $(date -u +%FT%TZ)"
lscpu | grep -E '^(Model name|CPU\(s\)|Thread)'; free -m; swapon --show; df -h "$W" | tail -1
(nvidia-smi >/dev/null 2>&1 && echo "graphics card: yes") || echo "graphics card: none"
docker pull -q "$IMAGE"; docker image inspect "$IMAGE" --format '{{index .RepoDigests 0}}'
docker run --rm --entrypoint /app/llama-server "$IMAGE" --version 2>&1 | head -3
echo "== the files in $REPO"
curl -fsSL "https://huggingface.co/api/models/$REPO/tree/main" | jq -r '.[]|select(.path|endswith(".gguf"))|"\(.path)\t\(.size)"' | tee "$OUT/files.tsv"
curl -fsSL "https://huggingface.co/api/models/$REPO" | jq -r '"revision \(.sha), changed \(.lastModified), license \(.cardData.license // "-")"'
echo -e "file\tfile_gb\tstarted\tstart_s\tresult\tprompt_tokens\tprompt_tok_s\tanswer_tokens\tanswer_tok_s\twall_s\tmem_available_before_mb\tmem_available_min_mb\tswap_used_max_mb\tdisk_read_gb" > "$OUT/speed.tsv"
for q in $QUANTS; do
  f=$(awk -F'\t' -v q="-$q.gguf" 'index($1,q){print $1; exit}' "$OUT/files.tsv")
  [ -n "$f" ] || { echo "no file for $q"; continue; }
  size=$(awk -F'\t' -v f="$f" '$1==f{print $2}' "$OUT/files.tsv"); gb=$(python3 -c "print(round($size/1e9,2))")
  echo "== $f, $gb GB"; t=$(date +%s)
  curl -fsSL --retry 3 -o "$W/m.gguf" "https://huggingface.co/$REPO/resolve/main/$f" || { echo "download failed"; continue; }
  echo "downloaded in $(( $(date +%s)-t )) s, $(stat -c %s "$W/m.gguf") bytes"
  sync; echo 3 | sudo -n tee /proc/sys/vm/drop_caches >/dev/null 2>&1
  before=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
  # no network inside: the model answers from the file alone
  docker network create --internal glimmernet >/dev/null 2>&1
  docker run -d --name glimmer --network glimmernet -v "$W:/m:ro" "$IMAGE" -m /m/m.gguf -c "$CTX" -t "$(nproc)" -np 1 --host 0.0.0.0 --port 8080 --jinja >/dev/null
  ip=$(docker inspect glimmer --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
  ( while docker inspect glimmer >/dev/null 2>&1; do awk '/MemAvailable/{a=$2}/SwapTotal/{t=$2}/SwapFree/{f=$2}END{print int(a/1024), int((t-f)/1024)}' /proc/meminfo; sleep 2; done ) > "$W/mem" & mon=$!
  r0=$(awk '$3 ~ /^(sd[a-z]|nvme[0-9]n[0-9])$/{s+=$6}END{print s*512}' /proc/diskstats)
  t=$(date +%s); up=no
  for i in $(seq 1 120); do
    curl -fs -m 2 "http://$ip:8080/health" >/dev/null && { up=yes; break; }
    [ "$(docker inspect glimmer --format '{{.State.Running}}')" = true ] || break; sleep 2
  done
  start=$(( $(date +%s)-t )); echo "started: $up after $start s"
  if [ $up = yes ]; then
    jq -n '{messages:[{role:"user",content:"Explain in about 80 words what a Kubernetes pod is."}],temperature:0,seed:1,max_tokens:160,reasoning_effort:"low"}' > "$W/q.json"
    t=$(date +%s)
    curl -s -m "$MAXWAIT" "http://$ip:8080/v1/chat/completions" -H 'content-type: application/json' -d @"$W/q.json" > "$OUT/answer-$q.json"; rc=$?
    wall=$(( $(date +%s)-t )); res=answered; [ $rc = 28 ] && res="no answer in $MAXWAIT s"; [ $rc != 0 ] && [ $rc != 28 ] && res="failed, curl $rc"
    line=$(jq -r '[.timings.prompt_n,.timings.prompt_per_second,.timings.predicted_n,.timings.predicted_per_second]|map(if type=="number" then (.*100|round/100) else "-" end)|@tsv' "$OUT/answer-$q.json" 2>/dev/null); [ -n "$line" ] || line=$'-\t-\t-\t-'
    jq -r '.choices[0].message' "$OUT/answer-$q.json" 2>/dev/null
    docker logs glimmer 2>&1 | grep -E "eval time|tokens per second|n_tokens" | tail -5
  else res="did not start"; wall=0; line=$'-\t-\t-\t-'; fi
  docker logs glimmer > "$OUT/server-$q.log" 2>&1; docker inspect glimmer --format 'state {{.State.Status}} exit {{.State.ExitCode}} oom {{.State.OOMKilled}}'
  r1=$(awk '$3 ~ /^(sd[a-z]|nvme[0-9]n[0-9])$/{s+=$6}END{print s*512}' /proc/diskstats)
  docker rm -f glimmer >/dev/null; wait $mon 2>/dev/null
  echo -e "$q\t$gb\t$up\t$start\t$res\t$line\t$wall\t$before\t$(awk '{print $1}' "$W/mem" | sort -n | head -1)\t$(awk '{print $2}' "$W/mem" | sort -n | tail -1)\t$(python3 -c "print(round(($r1-$r0)/1e9,1))")" >> "$OUT/speed.tsv"
  rm -f "$W/m.gguf"
done
docker network rm glimmernet >/dev/null 2>&1
echo "== result"; column -t -s $'\t' "$OUT/speed.tsv"
