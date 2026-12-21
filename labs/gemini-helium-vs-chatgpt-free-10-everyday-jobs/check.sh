#!/usr/bin/env bash
# The same ten everyday jobs for Google's Gemini Helium and for the model behind ChatGPT's free plan (GPT-6 Luna).
#   GEMINI_LAB_API_KEY=... OPENAI_LAB_API_KEY=... bash check.sh     keys with a spend limit, not your main ones
#   MOCK=1 bash check.sh                     no key, no calls: checks the checkers
set -euo pipefail
cd "$(dirname "$0")"
[ -n "${MOCK:-}" ] || { [ -n "${OPENAI_LAB_API_KEY:-}" ] && [ -n "${GEMINI_LAB_API_KEY:-}" ]; } || { echo "cannot run here: set GEMINI_LAB_API_KEY and OPENAI_LAB_API_KEY (keys with a spend limit), or MOCK=1 to test without calls"; exit 1; }
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; R=0
python3 run.py "$OUT" 2>&1 | tee "$OUT/run.log" || R=$?
if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "EVIDENCE_TGZ_BEGIN"; tar -czf - -C "$OUT" . | base64 -w0; echo; echo "EVIDENCE_TGZ_END"; fi
exit $R
