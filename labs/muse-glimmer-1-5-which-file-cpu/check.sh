#!/usr/bin/env bash
# Which file of Muse Glimmer 1.5 (30B) is the fastest on a 16 GB computer without a graphics card: five files, the same
# question, the same number of answer tokens. Two kinds of file (K and IQ) at two sizes each, so the kind and the size
# can be told apart. Run 2 goes through the files in the opposite order. A file can be given as name:threads, to see
# whether more processor helps it. FILES, IMAGE and REVISION of the first pair of runs are in README.md. Needs Docker, curl, jq, python3, 20 GB of disk.
set -uo pipefail
cd "$(dirname "$0")"
OUT="${OUT:-evidence/local}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
exec > >(tee "$OUT/run.log") 2>&1
IMAGE="${IMAGE:-ghcr.io/ggml-org/llama.cpp:server}"
REPO="${REPO:-unsloth/Muse-Glimmer-1.5-30B-GGUF}"; REVISION="${REVISION:-ed6648bec6218743a833b54606b4ab8a6fce0d87}"
FILES="${FILES:-UD-Q2_K_XL UD-Q4_K_XL UD-IQ2_XXS}"; THREADS="${THREADS:-UD-Q2_K_XL:2 UD-Q4_K_XL:2}"
TOKENS="${TOKENS:-48}"; LIMIT="${LIMIT:-300}"; STOP_AFTER="${STOP_AFTER:-1320}"
case "$OUT" in *run2) FILES=$(echo $FILES | tr ' ' '\n' | tac | xargs); THREADS=$(echo $THREADS | tr ' ' '\n' | tac | xargs);; esac
W="$(mktemp -d)"; T0=$(date +%s)
trap 'docker rm -f glimmer >/dev/null 2>&1; rm -rf "$W"' EXIT
echo "== the machine, $(date -u +%FT%TZ)"
lscpu | grep -E '^(Model name|CPU\(s\)|Thread|Flags)' | sed -E 's/^Flags.*(avx512_vnni|avx_vnni).*/has \1/; s/^Flags.*/no VNNI/'; free -m; swapon --show
(nvidia-smi >/dev/null 2>&1 && echo "graphics card: yes") || echo "graphics card: none"
docker pull -q "$IMAGE"; docker image inspect "$IMAGE" --format '{{index .RepoDigests 0}}'; docker run --rm --entrypoint /app/llama-server "$IMAGE" --version 2>&1 | head -2
curl -fsSL "https://huggingface.co/api/models/$REPO" | jq -r '"newest revision today: \(.sha), changed \(.lastModified)"'; echo "used here: $REVISION"; echo "order: $FILES $THREADS"
docker network create --internal glimmernet >/dev/null 2>&1
echo -e "file\tthreads\tgb\tready_s\tended\tprompt_tokens\tprompt_tok_s\tanswer_tokens\tanswer_tok_s\tmem_available_min_mb\tswap_used_max_mb" > "$OUT/speed.tsv"
for e in $FILES $THREADS; do
  q=${e%%:*}; th=$(nproc); [ "$e" = "$q" ] || th=${e##*:}
  [ $(( $(date +%s)-T0 )) -lt "$STOP_AFTER" ] || { echo "no time left for $e"; echo -e "$q\t$th\t-\t-\tnot started, no time left" >> "$OUT/speed.tsv"; continue; }
  echo "== $q, $th threads"; t=$(date +%s)
  curl -fsSL --retry 3 -o "$W/m.gguf" "https://huggingface.co/$REPO/resolve/$REVISION/Muse-Glimmer-1.5-30B-$q.gguf" || { echo "download failed"; continue; }
  size=$(stat -c %s "$W/m.gguf"); gb=$(python3 -c "print(round($size/1e9,2))"); echo "downloaded in $(( $(date +%s)-t )) s, $size bytes"
  sync; echo 3 | sudo -n tee /proc/sys/vm/drop_caches >/dev/null 2>&1; sudo -n sh -c 'swapoff -a && swapon -a' 2>/dev/null
  # no network inside: the model answers from the file alone
  docker run -d --name glimmer --network glimmernet -v "$W:/m:ro" "$IMAGE" -m /m/m.gguf -c 4096 -t "$th" -np 1 --host 0.0.0.0 --port 8080 --jinja >/dev/null
  ip=$(docker inspect glimmer --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
  ( while docker inspect glimmer >/dev/null 2>&1; do awk '/MemAvailable/{a=$2}/SwapTotal/{t=$2}/SwapFree/{f=$2}END{print int(a/1024), int((t-f)/1024)}' /proc/meminfo; sleep 2; done ) > "$W/mem" & mon=$!
  t=$(date +%s); for i in $(seq 1 180); do curl -fs -m 2 "http://$ip:8080/health" >/dev/null && break; [ "$(docker inspect glimmer --format '{{.State.Running}}')" = true ] || break; sleep 2; done
  ready=$(( $(date +%s)-t )); echo "ready after $ready s"
  jq -n --argjson n "$TOKENS" '{messages:[{role:"user",content:"Explain in about 80 words what a Kubernetes pod is."}],temperature:0,seed:1,max_tokens:$n,reasoning_effort:"low"}' > "$W/q.json"
  curl -s -m "$LIMIT" "http://$ip:8080/v1/chat/completions" -H 'content-type: application/json' -d @"$W/q.json" > "$OUT/answer-$q-t$th.json"; rc=$?
  line=$(jq -r '[(.choices[0].finish_reason // "-"),.timings.prompt_n,(.timings.prompt_per_second*100|round/100),.timings.predicted_n,(.timings.predicted_per_second*100|round/100)]|@tsv' "$OUT/answer-$q-t$th.json" 2>/dev/null)
  [ -n "$line" ] || line="no answer, curl $rc"$'\t-\t-\t-\t-'
  docker logs glimmer 2>&1 | grep -E "eval time|repack|buffer size|file type|general.file_type|tokens per second" | tail -14
  docker inspect glimmer --format 'state {{.State.Status}} exit {{.State.ExitCode}} oom {{.State.OOMKilled}}'
  docker rm -f glimmer >/dev/null; wait $mon 2>/dev/null; rm -f "$W/m.gguf"
  echo -e "$q\t$th\t$gb\t$ready\t$line\t$(awk '{print $1}' "$W/mem" | sort -n | head -1)\t$(awk '{print $2}' "$W/mem" | sort -n | tail -1)" >> "$OUT/speed.tsv"
done
docker network rm glimmernet >/dev/null 2>&1
echo "== result, fastest first, $(( $(date +%s)-T0 )) s in all"; (head -1 "$OUT/speed.tsv"; tail -n +2 "$OUT/speed.tsv" | sort -t$'\t' -k9,9gr) | column -t -s $'\t'
