#!/usr/bin/env bash
# One command, on your laptop: verify a real Bitcoin Core release and four fakes inside a throwaway Debian container.
# Needs Docker. Downloads about 50 MB from bitcoincore.org and clones github.com/bitcoin-core/guix.sigs.
# Nothing is installed on your machine and nothing is run.
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
docker run --rm -v "$PWD:/lab" -e OUT="/lab/$OUT" -e VERSION="${VERSION:-31.1}" debian:bookworm-slim bash -c '
  apt-get -qq update >/dev/null && apt-get -qq install -y --no-install-recommends curl ca-certificates gnupg git python3 >/dev/null
  bash /lab/run.sh'
