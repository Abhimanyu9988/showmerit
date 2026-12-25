#!/usr/bin/env bash
# Ask ChatGPT (OpenAI's newest gpt model our key sees) for an article title. Attempt 1 asks, attempt 2 does nothing.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; case $OUT in *run2) exit 0;; esac; python3 ask.py | tee "$OUT/answer.txt"
