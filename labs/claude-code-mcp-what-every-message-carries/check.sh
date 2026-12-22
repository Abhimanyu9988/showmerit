#!/usr/bin/env bash
# What do MCP servers add to every message of Claude Code? 0, 1, 3, 5 and 7 official servers, with tool search (the default)
# and without it, plus the settings and gateways that switch it off. Claude Code and the servers are real, the model is a
# stand-in on this machine: no AI, no account, no key. Linux amd64, Node.js 22 or later, uv is installed by the script.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT"
W=$(mktemp -d /tmp/lab.XXXXXX); export PORT=8377; fail=0
NEW=2.1.353 BEFORE=2.1.303 AFTER=2.1.304   # the docs say a gateway got tool search by default in 2.1.304
M=@modelcontextprotocol

# --- tools, pinned
v=$(curl -fsSL https://nodejs.org/dist/index.json | python3 -c "import json,sys;print(next(r['version'] for r in json.load(sys.stdin) if r['version'].startswith('v24.')))")
mkdir -p "$W/node"; curl -fsSL "https://nodejs.org/dist/$v/node-$v-linux-x64.tar.xz" | tar -xJ -C "$W/node" --strip-components=1
export PATH=$W/node/bin:/usr/local/bin:/usr/bin:/bin
for c in $NEW $BEFORE $AFTER; do npm install --silent --no-fund --no-audit --prefix "$W/cc-$c" "@anthropic-ai/claude-code@$c" >/dev/null 2>&1; done
npm install --silent --no-fund --no-audit --prefix "$W/mcp" $M/server-filesystem@2.5.0 $M/server-memory@2.2.4 $M/server-sequential-thinking@2.2.2 $M/server-everything@2.5.0 >/dev/null 2>&1
python3 -m venv "$W/py" && "$W/py/bin/pip" -q install mcp-server-fetch==2026.12.18 mcp-server-git==2026.12.18 mcp-server-time==2026.12.18
python3 -m venv "$W/count" && "$W/count/bin/pip" -q install tiktoken==0.12.0
{ date -u +'%F %T UTC'; echo "node $(node --version)"; for c in $NEW $BEFORE $AFTER; do "$W/cc-$c/node_modules/.bin/claude" --version; done
  echo "npm dist-tags now: $(npm view @anthropic-ai/claude-code dist-tags --json | tr -d '\n ')"; ls "$W/mcp/node_modules/.bin" | grep mcp; "$W/py/bin/pip" list 2>/dev/null | grep mcp; "$W/count/bin/pip" list 2>/dev/null | grep tiktoken; } | tee "$OUT/versions.txt"

# --- the servers, in this order: the first 1, 3, 5 or 7 are used
mkdir -p "$W/files" "$W/repo"; (cd "$W/repo" && git init -q . && git -c user.name=Lab -c user.email=lab@example.com commit -q --allow-empty -m "first commit")
config() { # how many servers, and optionally the one that gets alwaysLoad
  python3 - "$W" "$1" "${2:-}" <<'P'
import json, sys
w, n, always = sys.argv[1], int(sys.argv[2]), sys.argv[3]
b = f"{w}/mcp/node_modules/.bin/mcp-server-"
s = [("filesystem", b + "filesystem", [f"{w}/files"]), ("memory", b + "memory", []), ("fetch", f"{w}/py/bin/mcp-server-fetch", []),
     ("git", f"{w}/py/bin/mcp-server-git", ["--repository", f"{w}/repo"]), ("time", f"{w}/py/bin/mcp-server-time", []),
     ("sequential-thinking", b + "sequential-thinking", []), ("everything", b + "everything", [])][:n]
print(json.dumps({"mcpServers": {k: {"command": c, "args": a, "env": {"MEMORY_FILE_PATH": f"{w}/memory.jsonl"}, **({"alwaysLoad": True} if k == always else {})} for k, c, a in s}}))
P
}
run() { # case, version, servers, extra settings (VAR=value ...)
  local name=$1 cc=$2 n=$3; shift 3
  local d=$W/c/$name; mkdir -p "$d/home" "$d/proj" "$d/req"; rm -f "$W/memory.jsonl"
  config "$n" "${ALWAYS:-}" >"$d/mcp.json"
  REQ_DIR=$d/req STEPS=${STEPS:-} REJECT=${REJECT:-} python3 "$HERE/stand_in.py" & local srv=$!; sleep 1
  (cd "$d/proj" && env -i PATH="$PATH" HOME="$d/home" SHELL=/bin/bash ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=made-up-not-a-real-key \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 MCP_TIMEOUT=60000 "$@" \
    timeout 120 "$W/cc-$cc/node_modules/.bin/claude" -p "run the lab" --model claude-opus-5-5 --strict-mcp-config --mcp-config "$d/mcp.json" \
    --allowedTools "Bash(echo:*)" mcp__memory </dev/null >"$d/out.txt" 2>&1); local code=$?
  kill $srv; wait $srv 2>/dev/null
  "$W/count/bin/python" "$HERE/count.py" "$name" "$d/req" "$OUT/sizes.tsv" || fail=1
  printf '%s\texit %s\t%s\n' "$name" "$code" "$(head -c 200 "$d/out.txt" | tr '\n' ' ')" >>"$OUT/screen.tsv"
}

# --- 1. the first message, more and more servers
for n in 0 1 3 5 7; do run "default-$n-servers" $NEW $n; done
for n in 0 1 3 5 7; do run "tool-search-off-$n-servers" $NEW $n ENABLE_TOOL_SEARCH=false; done
# --- 2. what else switches it off, with no server and with seven
for n in 0 7; do
  run "no-betas-$n-servers" $NEW $n CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1
  run "no-betas-and-tool-search-true-$n-servers" $NEW $n CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1 ENABLE_TOOL_SEARCH=true
  run "auto-$n-servers" $NEW $n ENABLE_TOOL_SEARCH=auto
  REJECT=1 run "gateway-refuses-$n-servers" $NEW $n
  run "gateway-$BEFORE-$n-servers" $BEFORE $n
  run "gateway-$AFTER-$n-servers" $AFTER $n
done
ALWAYS=filesystem run "always-load-filesystem-7-servers" $NEW 7
# --- 3. the way back: an administrator's settings file on this machine, while the switch stays on
managed() { sudo mkdir -p /etc/claude-code; echo "$1" | sudo tee /etc/claude-code/managed-settings.json >/dev/null; }
if sudo -n true 2>/dev/null && [ ! -e /etc/claude-code/managed-settings.json ]; then
  managed '{"env":{"ENABLE_TOOL_SEARCH":"true"}}'
  run "no-betas-managed-env-tool-search-7-servers" $NEW 7 CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1
  managed '{"toolSearchEnabled":true}'
  run "no-betas-managed-toolSearchEnabled-7-servers" $NEW 7 CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1
  managed '{"env":{"ENABLE_TOOL_SEARCH":"true","CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS":"1"}}'
  run "both-in-managed-env-7-servers" $NEW 7
  sudo rm /etc/claude-code/managed-settings.json
fi
# --- 4. whole jobs: one MCP call, and ten plain commands that use no MCP server at all
FACT='{"entities":[{"name":"Abhi","entityType":"person","observations":["drinks black coffee"]}]}'
STEPS="[[\"ToolSearch\",{\"query\":\"select:mcp__memory__create_entities\",\"max_results\":5}],[\"mcp__memory__create_entities\",$FACT]]" run job-one-mcp-call-default $NEW 7
grep -q "black coffee" "$W/memory.jsonl" || { echo "the memory server wrote nothing (default)"; fail=1; }
STEPS="[[\"mcp__memory__create_entities\",$FACT]]" run job-one-mcp-call-tool-search-off $NEW 7 ENABLE_TOOL_SEARCH=false
grep -q "black coffee" "$W/memory.jsonl" || { echo "the memory server wrote nothing (off)"; fail=1; }
TEN=$(python3 -c 'import json;print(json.dumps([["Bash",{"command":f"echo step {i}","description":"Print a line"}] for i in range(10)]))')
for n in 0 7; do
  STEPS=$TEN run "job-ten-commands-default-$n-servers" $NEW $n
  STEPS=$TEN run "job-ten-commands-tool-search-off-$n-servers" $NEW $n ENABLE_TOOL_SEARCH=false
done
echo; column -t -s$'\t' "$OUT/sizes.tsv"; echo; cat "$OUT/screen.tsv"
exit $fail
