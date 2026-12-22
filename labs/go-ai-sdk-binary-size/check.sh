#!/usr/bin/env bash
# How big is a small Go program with Anthropic's or OpenAI's SDK in it, before and after their size fixes, and does a normal
# upgrade get you the fix? Builds only: nothing is started, no API key, no cloud account. Needs Docker. About 15 minutes.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); : >"$OUT/results.tsv"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
for i in "${GO_MAIN:-golang:1.27} full" "${GO_OLD:-golang:1.26} short"; do set -- $i
  for t in 1 2 3 4; do docker pull -q "$1" && break; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"
  docker run --rm -v "$PWD:/lab:ro" -v "$OUT:/out" "$1" bash /lab/inside.sh "$2"
done
date -u +"end %FT%TZ"; sha256sum "$OUT/results.tsv"
