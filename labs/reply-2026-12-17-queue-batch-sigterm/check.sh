#!/usr/bin/env bash
# Does a graceful stop during an outage keep the Collector's queue on disk? Our article's settings, then the settings in
# open-telemetry/opentelemetry-collector#16705. Official release binaries, no cloud, $0. Needs python3 and curl.
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" .bin
# Same-day retests: 0.165.0 plus whatever release is newest today (0.167.0 when this was written).
newest=$(gh api repos/open-telemetry/opentelemetry-collector-releases/releases/latest --jq .tag_name 2>/dev/null | sed 's/^v//' || true)
VERSIONS=${VERSIONS:-$(printf '%s\n' 0.165.0 "${newest:-0.167.0}" | sort -uV | xargs)}
echo "Collector contrib versions: $VERSIONS (newest release looked up $(date -u +%FT%TZ): ${newest:-lookup failed})" | tee "$OUT/versions.txt"
for v in $VERSIONS; do
  [ -x ".bin/$v/otelcol-contrib" ] && continue
  base=https://github.com/open-telemetry/opentelemetry-collector-releases/releases/download/v$v; f=otelcol-contrib_${v}_linux_amd64.tar.gz
  mkdir -p ".bin/$v"; curl -fsSL -o ".bin/$f" "$base/$f"; curl -fsSL -o ".bin/$f.sha256" "$base/$f.sha256"
  echo "$(cut -d" " -f1 ".bin/$f.sha256")  .bin/$f" | sha256sum -c -
  tar -xzf ".bin/$f" -C ".bin/$v" otelcol-contrib
done
# The article's cases (ours-*) ran in https://github.com/Abhimanyu9988/showmerit/actions/runs/50081063482 ; set ONLY= to run everything.
export ONLY=${ONLY-journald} REPEATS=${REPEATS:-2}
python3 run.py "$OUT" $VERSIONS
