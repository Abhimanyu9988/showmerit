#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; date -u | tee "$OUT/result.txt"; python3 lab.py "$OUT" | tee -a "$OUT/result.txt"
