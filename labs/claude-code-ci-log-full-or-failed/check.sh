#!/usr/bin/env bash
# Three real failed GitHub Actions builds of ours. Claude Code gets the whole `gh run view --log-failed` output, or only the 60 lines above the first error line.
#   CLAUDE_LAB_API_KEY=... bash check.sh     needs node, python3 and grep; use a key with a spend limit
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); W=$(mktemp -d)
[ -n "${CLAUDE_LAB_API_KEY:-}" ] || { echo "set CLAUDE_LAB_API_KEY"; exit 1; }
mkdir -p "$W/npm" "$W/claude"; export PATH="$W/npm/bin:$PATH"
env -u CLAUDE_LAB_API_KEY npm install -g --silent --prefix "$W/npm" @anthropic-ai/claude-code@2.1.357
# The key reaches Claude Code through a file, not the environment.
( umask 077; printf %s "$CLAUDE_LAB_API_KEY" > "$W/key"; printf '{"apiKeyHelper": "cat %s"}' "$W/key" > "$W/settings.json" ); export CLAUDE_SETTINGS="$W/settings.json" CLAUDE_HOME="$W/claude"
{ claude --version; grep --version | head -1; sha256sum builds/*.log; date -u; } | tee "$OUT/versions.txt"
RC=0; env -u CLAUDE_LAB_API_KEY python3 run.py "$OUT" 2>&1 | tee "$OUT/run.log" || RC=$?
rm -f "$W/key"; exit $RC
