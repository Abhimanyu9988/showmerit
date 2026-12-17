#!/usr/bin/env bash
# Moving the batch processor's 24-span cap into the Kafka exporter: what does min_size do when only max_size is set?
# Official Collector release binary + Redpanda in Docker, no cloud, $0. Needs Linux x86-64, docker, python3, curl, gh.
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" .bin
REL=open-telemetry/opentelemetry-collector-releases
V=${V:-0.167.0}
newest=$(gh api "repos/$REL/releases/latest" --jq .tag_name || echo unknown)
echo "tested: contrib v$V; newest release on $(date -u +%FT%TZ): $newest" | tee "$OUT/versions.txt"
f=otelcol-contrib_${V}_linux_amd64.tar.gz; base=https://github.com/$REL/releases/download/v$V
curl -fsSL -o ".bin/$f" "$base/$f"; curl -fsSL -o ".bin/$f.sha256" "$base/$f.sha256"
echo "$(cut -d" " -f1 ".bin/$f.sha256")  .bin/$f" | sha256sum -c -
tar -xzf ".bin/$f" -C .bin otelcol-contrib; .bin/otelcol-contrib --version | tee -a "$OUT/versions.txt"
docker rm -f rp >/dev/null 2>&1 || true
docker run -d --name rp -p 9092:9092 docker.redpanda.com/redpandadata/redpanda:latest redpanda start --mode dev-container --smp 1 \
  --kafka-addr PLAINTEXT://0.0.0.0:9092 --advertise-kafka-addr PLAINTEXT://localhost:9092 >/dev/null
for i in $(seq 60); do docker exec rp rpk cluster health 2>/dev/null | grep -q 'Healthy:.*true' && break; sleep 1; done
docker exec rp rpk version | tee -a "$OUT/versions.txt"
python3 lab.py "$OUT"
docker rm -f rp >/dev/null
