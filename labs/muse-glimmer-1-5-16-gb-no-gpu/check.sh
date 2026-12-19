#!/usr/bin/env bash
# Part 2: whole answers. The biggest of the three files goes first this time, then the smallest, so the order can't
# explain the speed. Same machine type, same llama.cpp image as speed.sh. Needs Docker, curl, python3, jq, 16 GB of disk.
set -uo pipefail
cd "$(dirname "$0")"; HERE="$PWD"
OUT="${OUT:-evidence/local}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
exec > >(tee "$OUT/run.log") 2>&1
IMAGE="${IMAGE:-ghcr.io/ggml-org/llama.cpp@sha256:1643806f19c11bb7fbc84716d09ca3a7ee66b39b944e53d05e84e7e8d04340c6}"
BASE="https://huggingface.co/unsloth/Muse-Glimmer-1.5-30B-GGUF/resolve/${REVISION:-2f2d818a542e31d00203291df69713c8fbbf11bf}"
W="$(mktemp -d)"
trap 'docker rm -f glimmer >/dev/null 2>&1; rm -rf "$W"' EXIT
python3 -c 'import yaml' 2>/dev/null || pip install -q pyyaml
echo "== the machine, $(date -u +%FT%TZ)"
lscpu | grep -E '^(Model name|CPU\(s\)|Thread)'; free -m; swapon --show
(nvidia-smi >/dev/null 2>&1 && echo "graphics card: yes") || echo "graphics card: none"
docker pull -q "$IMAGE"; docker network create --internal glimmernet >/dev/null 2>&1
echo -e "file\tquestion\tended\tchecked\tfirst_word_s\tanswer_starts_s\tall_s\ttokens\ttok_s\twords_thinking\twords_answer" > "$OUT/answers.tsv"
one() { # file label, seconds per answer, questions...
  local q=$1 limit=$2; shift 2; local t ip
  echo "== $q"; t=$(date +%s)
  curl -fsSL --retry 3 -o "$W/m.gguf" "$BASE/Muse-Glimmer-1.5-30B-$q.gguf" || { echo "download failed"; return; }
  echo "downloaded in $(( $(date +%s)-t )) s, $(stat -c %s "$W/m.gguf") bytes"
  sync; echo 3 | sudo -n tee /proc/sys/vm/drop_caches >/dev/null 2>&1
  docker run -d --name glimmer --network glimmernet -v "$W:/m:ro" "$IMAGE" -m /m/m.gguf -c 4096 -t "$(nproc)" -np 1 --host 0.0.0.0 --port 8080 --jinja >/dev/null
  ip=$(docker inspect glimmer --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
  t=$(date +%s); for i in $(seq 1 120); do curl -fs -m 2 "http://$ip:8080/health" >/dev/null && break; sleep 2; done
  echo "ready after $(( $(date +%s)-t )) s"
  python3 "$HERE/ask.py" "http://$ip:8080" "$OUT" "$q" "$limit" "$@"
  free -m; docker logs glimmer 2>&1 | grep -E "eval time" | tail -8
  docker rm -f glimmer >/dev/null; rm -f "$W/m.gguf"
}
one UD-Q4_K_XL 420 pod cron regex
one UD-IQ2_XXS 240 pod
docker network rm glimmernet >/dev/null 2>&1
echo "== result"; column -t -s $'\t' "$OUT/answers.tsv"
