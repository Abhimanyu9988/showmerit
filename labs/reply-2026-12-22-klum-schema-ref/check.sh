#!/usr/bin/env bash
# One command: downloads four Helm versions and the klum chart from git, renders it (helm template only), checks the results.
# No cluster, no cloud.
set -euo pipefail
cd "$(dirname "$0")"
for t in curl git python3 sha256sum; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
OUT=${OUT:-evidence/local} bash run.sh
