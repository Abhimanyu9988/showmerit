#!/usr/bin/env bash
# Five fresh readers for one short text. Each is a new, empty Claude API call: no project, no topic, no earlier score.
# Attempt 1 asks readers 1 to 3, attempt 2 asks readers 4 and 5. Every first answer counts, nothing is asked again.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; python3 read.py "$OUT"
