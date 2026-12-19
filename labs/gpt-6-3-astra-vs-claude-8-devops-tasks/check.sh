#!/usr/bin/env bash
# One command: ask GPT-6.3 Astra, Claude Fable 5.2, Opus 5.5, Sonnet 5.5 and Haiku 5.5 the same 8 DevOps tasks, check every answer
# with code (run the jq filter, the regex, the cron schedule, the Python fix; parse the YAML; compare exact numbers),
# and price every call from the usage the API returns. Needs python3 and jq. Costs about $0.60 in model calls per run (measured: $0.582 and $0.590).
#
#   CLAUDE_LAB_API_KEY=... OPENAI_LAB_API_KEY=... bash check.sh   # separate keys with a spend limit, not your main ones
#   MOCK=1 bash check.sh                              # no key, no calls: checks the checkers with canned answers
#
# Results land in $OUT (default evidence/local): run.log, models.json, results.tsv, summary.txt and answers/.
# The keys are read from the environment only. They are never printed or written to evidence.
set -euo pipefail
cd "$(dirname "$0")"
command -v python3 >/dev/null || { echo "missing: python3"; exit 1; }
command -v jq >/dev/null || { echo "missing: jq"; exit 1; }
python3 -c 'import yaml' 2>/dev/null || python3 -m pip install -q pyyaml==6.0.3 2>/dev/null \
  || python3 -m pip install -q --break-system-packages pyyaml==6.0.3
if [ -z "${MOCK:-}" ] && { [ -z "${CLAUDE_LAB_API_KEY:-}" ] || [ -z "${OPENAI_LAB_API_KEY:-}" ]; }; then
  echo "cannot run here: set CLAUDE_LAB_API_KEY and OPENAI_LAB_API_KEY (keys with a spend limit), or MOCK=1 to test without calls"; exit 1
fi
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
python3 run.py "$OUT" 2>&1 | tee "$OUT/run.log"
# On GitHub Actions, also print the whole evidence folder into the job log (gzip + base64 between two markers), so the
# files can be rebuilt byte for byte from the log alone. It holds no keys: run.py never writes one.
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  echo "EVIDENCE_TGZ_BEGIN"; tar -czf - -C "$OUT" . | base64 -w0; echo; echo "EVIDENCE_TGZ_END"
fi
