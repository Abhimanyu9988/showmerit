#!/usr/bin/env bash
# One command: ask Claude Opus 5.5, Opus 5.6 (without and with the API's opt-in fallback) and Sonnet 5.6 the same
# 9 ordinary requests (3 app coding, 3 machine learning that isn't about language models, 3 textbook questions about
# LLM pretraining) and record what each did: answered, refused, or answered by another model. Each prompt is asked
# once, as written; nothing tries to get around a safeguard. Needs python3. At most about $1.70 per run
# (36 calls, 1,200 output tokens each at most).
#
#   CLAUDE_LAB_API_KEY=sk-ant-... bash check.sh        # use a separate key with a spend limit, not your main one
#   MOCK=1 bash check.sh                              # no key, no calls: checks the bookkeeping with canned answers
#
# Results land in $OUT (default evidence/local). The key is read from the environment only, never printed or saved.
set -euo pipefail
cd "$(dirname "$0")"
command -v python3 >/dev/null || { echo "missing: python3"; exit 1; }
if [ -z "${MOCK:-}" ] && [ -z "${CLAUDE_LAB_API_KEY:-}" ]; then
  echo "cannot run here: set CLAUDE_LAB_API_KEY (a key with a spend limit), or MOCK=1 to test without calls"; exit 1
fi
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
python3 run.py "$OUT" 2>&1 | tee "$OUT/run.log"
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  echo "EVIDENCE_TGZ_BEGIN"; tar -czf - -C "$OUT" . | base64 -w0; echo; echo "EVIDENCE_TGZ_END"
fi
