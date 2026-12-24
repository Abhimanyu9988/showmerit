#!/usr/bin/env bash
# Microsoft's Claude Code skill dotnet-sqlclient-upgrade (microsoft/microsoft-sql) against no skill, on one small .NET app.
# Claude Code may read and edit files only (no shell, no web), so no command it writes sees the key. Afterwards this script
# puts the original tests back, then builds and tests every result in an empty environment, with the key file gone.
#   CLAUDE_LAB_API_KEY=... bash check.sh     needs node, npm, python3, git, curl; use a key with a spend limit
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); W=$(mktemp -d)
[ -n "${CLAUDE_LAB_API_KEY:-}" ] || { echo "set CLAUDE_LAB_API_KEY"; exit 1; }
mkdir -p "$W/npm" "$W/claude" "$W/buildhome"; export PATH="$W/npm/bin:$PATH"
env -u CLAUDE_LAB_API_KEY npm install -g --silent --prefix "$W/npm" @anthropic-ai/claude-code@2.1.358
curl -sSL https://dot.net/v1/dotnet-install.sh -o "$W/dotnet-install.sh"
env -u CLAUDE_LAB_API_KEY bash "$W/dotnet-install.sh" --channel 10.0 --install-dir "$W/dotnet" > /dev/null
env -u CLAUDE_LAB_API_KEY git clone -q --depth 1 https://github.com/microsoft/microsoft-sql "$W/msql"
SKILL=$(grep -rlE '^name:[[:space:]]*"?dotnet-sqlclient-upgrade"?[[:space:]]*$' --include SKILL.md "$W/msql" | head -1)
[ -n "$SKILL" ] || { echo "skill dotnet-sqlclient-upgrade not found in microsoft/microsoft-sql"; exit 1; }
SKILL_DIR=$(dirname "$SKILL"); mkdir -p "$OUT/skill"; cp -r "$SKILL_DIR/." "$OUT/skill/"
# The key reaches Claude Code through a file, not the environment.
( umask 077; printf %s "$CLAUDE_LAB_API_KEY" > "$W/key"; printf '{"apiKeyHelper": "cat %s"}' "$W/key" > "$W/settings.json" )
export CLAUDE_SETTINGS="$W/settings.json" CLAUDE_HOME="$W/claude" LAB_WORK="$W/work" LAB_DOTNET="$W/dotnet" LAB_BUILDHOME="$W/buildhome" LAB_SKILL_DIR="$SKILL_DIR"
{ claude --version; "$W/dotnet/dotnet" --version; echo "microsoft/microsoft-sql $(git -C "$W/msql" rev-parse HEAD)"; echo "skill ${SKILL#$W/msql/}"; date -u; } | tee "$OUT/versions.txt"
RC=0; env -u CLAUDE_LAB_API_KEY python3 run.py "$OUT" sessions 2>&1 | tee "$OUT/run.log" || RC=$?
rm -f "$W/key" "$W/settings.json"   # gone before any model-written code is built or run
if grep -rqF "$CLAUDE_LAB_API_KEY" "$W/work" "$OUT"; then grep -rlF "$CLAUDE_LAB_API_KEY" "$OUT" | xargs -r rm -f; echo "key found in a session's files: nothing built"; exit 1; fi
[ $RC -eq 0 ] && { env -u CLAUDE_LAB_API_KEY python3 run.py "$OUT" build 2>&1 | tee -a "$OUT/run.log" || RC=$?; }
# Never upload the key: drop any evidence file that holds it.
LEAK=$(grep -rlF "$CLAUDE_LAB_API_KEY" "$OUT" || true)
if [ -n "$LEAK" ]; then echo "$LEAK" | xargs rm -f; echo "key found in evidence: those files removed"; exit 1; fi
exit $RC
