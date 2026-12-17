#!/usr/bin/env bash
# Does sending_queue.batch.max_size keep every span with the default in-memory queue, and does the alpha gate pdata.useProtoPooling change that?
# Official release binaries, no cloud, $0. Needs Linux x86-64, python3, curl, and gh (only to look up the newest release).
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" .bin
REL=open-telemetry/opentelemetry-collector-releases
if [ -z "${VERSIONS:-}" ]; then
  newest=$(gh api "repos/$REL/releases/latest" --jq .tag_name | sed 's/^v//')
  VERSIONS=$(printf '%s\n' 0.165.0 "$newest" | sort -uV | xargs)
fi
echo "Collector contrib versions: $VERSIONS (newest release looked up $(date -u +%FT%TZ))" | tee "$OUT/versions.txt"
for v in $VERSIONS; do
  base=https://github.com/$REL/releases/download/v$v; f=otelcol-contrib_${v}_linux_amd64.tar.gz
  mkdir -p ".bin/$v"; curl -fsSL -o ".bin/$f" "$base/$f"; curl -fsSL -o ".bin/$f.sha256" "$base/$f.sha256"
  echo "$(cut -d" " -f1 ".bin/$f.sha256")  .bin/$f" | sha256sum -c -
  tar -xzf ".bin/$f" -C ".bin/$v" otelcol-contrib; rm ".bin/$f"
  ".bin/$v/otelcol-contrib" --version | tee -a "$OUT/versions.txt"
  ".bin/$v/otelcol-contrib" featuregate pdata.useProtoPooling 2>&1 | tee -a "$OUT/versions.txt"
done
python3 run.py "$OUT" $VERSIONS
