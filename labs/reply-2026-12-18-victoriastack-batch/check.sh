#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" .work
C=7e42e8123126c589847498dbb4e7af944b6fabec
[ -d .work/vs ] || git clone -q https://github.com/VictoriaMetrics/VictoriaStack.git .work/vs
git -C .work/vs checkout -q $C
{ echo "date: $(date -u +%FT%TZ)"; echo "VictoriaStack: $(git -C .work/vs rev-parse HEAD)"
  echo "newest commit on their main: $(git -C .work/vs rev-parse origin/main)"; } | tee "$OUT/versions.txt"
python3 lab.py "$OUT"
