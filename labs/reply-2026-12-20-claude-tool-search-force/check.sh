#!/usr/bin/env bash
# anthropics/claude-code#118089: CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1 turns tool search off. A comment there says the Desktop
# setup text names ENABLE_TOOL_SEARCH=force in managed settings as the way to keep it on, untried from the CLI. This tries it.
# Claude Code and the MCP servers are real, the model is a stand-in on this machine: no AI, no account, no key, no real gateway.
# Linux amd64, sudo for the managed settings file. Run it on a throwaway machine.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT"
W=$(mktemp -d /tmp/lab.XXXXXX); export PORT=8377; fail=0
VERSIONS="2.1.345 2.1.351 2.1.353"; M=@modelcontextprotocol; MS=/etc/claude-code/managed-settings.json
[ -e $MS ] && { echo "$MS exists already, stopping"; exit 1; }
v=$(curl -fsSL https://nodejs.org/dist/index.json | python3 -c "import json,sys;print(next(r['version'] for r in json.load(sys.stdin) if r['version'].startswith('v24.')))")
mkdir -p "$W/node"; curl -fsSL "https://nodejs.org/dist/$v/node-$v-linux-x64.tar.xz" | tar -xJ -C "$W/node" --strip-components=1
export PATH=$W/node/bin:/usr/local/bin:/usr/bin:/bin
for c in $VERSIONS; do npm install --silent --no-fund --no-audit --prefix "$W/cc-$c" "@anthropic-ai/claude-code@$c" >/dev/null 2>&1; done
npm install --silent --no-fund --no-audit --prefix "$W/mcp" $M/server-filesystem@2.5.0 $M/server-memory@2.2.4 $M/server-everything@2.5.0 >/dev/null 2>&1
{ date -u +'%F %T UTC'; uname -sr; echo "node $(node --version)"; for c in $VERSIONS; do "$W/cc-$c/node_modules/.bin/claude" --version; done
  echo "npm dist-tags now: $(npm view @anthropic-ai/claude-code dist-tags --json | tr -d '\n ')"; } | tee "$OUT/versions.txt"
mkdir -p "$W/files"
python3 - "$W" >"$W/mcp.json" <<'P'
import json, sys
w = sys.argv[1]; b = f"{w}/mcp/node_modules/.bin/mcp-server-"
print(json.dumps({"mcpServers": {"filesystem": {"command": b + "filesystem", "args": [f"{w}/files"]},
  "memory": {"command": b + "memory", "args": [], "env": {"MEMORY_FILE_PATH": f"{w}/memory.jsonl"}}, "everything": {"command": b + "everything", "args": []}}}))
P
run() { # case, version, extra settings (VAR=value ...)
  local name=$2-$1 cc=$2; shift 2
  local d=$W/c/$name; mkdir -p "$d/home/.claude" "$d/proj" "$d/req"; rm -f "$W/memory.jsonl"
  [ -n "${USERSET:-}" ] && echo "$USERSET" >"$d/home/.claude/settings.json"
  REQ_DIR=$d/req STEPS=${STEPS:-} REJECT=${REJECT:-} python3 "$HERE/stand_in.py" & local srv=$!; sleep 1
  (cd "$d/proj" && env -i PATH="$PATH" HOME="$d/home" SHELL=/bin/bash ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=made-up-not-a-real-key \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 MCP_TIMEOUT=60000 "$@" \
    timeout 120 "$W/cc-$cc/node_modules/.bin/claude" -p "run the lab" --model claude-opus-5-5 --strict-mcp-config --mcp-config "$W/mcp.json" \
    --allowedTools "Bash(echo:*)" mcp__memory </dev/null >"$d/out.txt" 2>&1); local code=$?
  kill $srv; wait $srv 2>/dev/null
  python3 "$HERE/row.py" "$name" "$d/req" "$code" "$OUT/table.tsv" || fail=1
  printf '%s\texit %s\t%s\n' "$name" "$code" "$(head -c 300 "$d/out.txt" | tr '\n' ' ')" >>"$OUT/screen.tsv"
}
managed() { sudo mkdir -p /etc/claude-code; echo "$1" | sudo tee $MS >/dev/null; }
OFF=CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1
FACT='{"entities":[{"name":"Lab","entityType":"thing","observations":["written through a deferred tool"]}]}'
for c in $VERSIONS; do
  run default $c
  run switch $c $OFF
  run switch-and-true-in-shell $c $OFF ENABLE_TOOL_SEARCH=true
  run switch-and-force-in-shell $c $OFF ENABLE_TOOL_SEARCH=force
  USERSET='{"env":{"ENABLE_TOOL_SEARCH":"force"}}' run switch-and-force-in-user-settings $c $OFF
  managed '{"env":{"ENABLE_TOOL_SEARCH":"true"}}'
  run switch-and-true-in-managed $c $OFF
  managed '{"env":{"ENABLE_TOOL_SEARCH":"force"}}'
  run switch-and-force-in-managed $c $OFF
  REJECT=1 run switch-and-force-in-managed-gateway-refuses $c $OFF
  STEPS="[[\"ToolSearch\",{\"query\":\"select:mcp__memory__create_entities\",\"max_results\":5}],[\"mcp__memory__create_entities\",$FACT]]" \
    run switch-and-force-in-managed-one-mcp-call $c $OFF
  if grep -q "written through a deferred tool" "$W/memory.jsonl" 2>/dev/null; then echo "$c: the memory server saved the fact"; else echo "$c: the memory server wrote nothing"; fi | tee -a "$OUT/mcp-call.txt"
  managed '{"env":{"ENABLE_TOOL_SEARCH":"force","CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS":"1"}}'
  run both-in-managed $c
  sudo rm $MS
  run switch-after-the-file-is-gone $c $OFF
done
echo; cut -f1-8 "$OUT/table.tsv" | column -t -s$'\t'; echo; cat "$OUT/screen.tsv"
exit $fail
