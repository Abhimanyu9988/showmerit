#!/usr/bin/env bash
# Do the official MCP servers (github.com/modelcontextprotocol/servers) connect to Claude Code and do one small job each,
# with the commands from their own README? On Node 20, 22 and 24? And what do the usual "failed to connect" mistakes look like?
# Claude Code is real, the model is a stand-in on this machine: no AI, no account, no key. Linux amd64, curl, python3.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT/raw"
W=$(mktemp -d); export PORT=8377 CALL_FILE=$W/call.json RESULT_FILE=$W/result.json TOOLS_FILE=$W/tools.json
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 ENABLE_TOOL_SEARCH=false SHELL=/bin/bash NO_COLOR=1
CC=2.1.353
M=@modelcontextprotocol
EVERYTHING=$M/server-everything@2.5.0 FILESYSTEM=$M/server-filesystem@2.5.0 MEMORY=$M/server-memory@2.2.4 THINKING=$M/server-sequential-thinking@2.2.2
FETCH=mcp-server-fetch==2026.12.18 GIT=mcp-server-git==2026.12.18 TIME=mcp-server-time==2026.12.18
fail=0

# --- tools, each in its own folder, so a case can leave one out of PATH
for n in 20 22 24; do
  v=$(curl -fsSL https://nodejs.org/dist/index.json | python3 -c "import json,sys;print(next(r['version'] for r in json.load(sys.stdin) if r['version'].startswith('v$n.')))")
  mkdir -p "$W/node$n"; curl -fsSL "https://nodejs.org/dist/$v/node-$v-linux-x64.tar.xz" | tar -xJ -C "$W/node$n" --strip-components=1
done
UV=$(curl -fsSL https://pypi.org/pypi/uv/json | python3 -c 'import json,sys;print(json.load(sys.stdin)["info"]["version"])')
python3 -m venv "$W/uvenv" && "$W/uvenv/bin/pip" -q install "uv==$UV"; mkdir -p "$W/uv"; cp "$W/uvenv/bin/uv" "$W/uvenv/bin/uvx" "$W/uv/"
PATH=$W/node24/bin:$PATH npm install --silent --no-fund --no-audit --prefix "$W/cc" "@anthropic-ai/claude-code@$CC" >"$OUT/raw/npm-claude.log" 2>&1
CLAUDE=$(readlink -f "$W/cc/node_modules/.bin/claude")
BASE=/usr/bin:/bin   # no node and no uvx in here
{ date -u +'%F %T UTC'; "$CLAUDE" --version; for n in 20 22 24; do echo "node $("$W/node$n/bin/node" --version), npm $(PATH=$W/node$n/bin:$BASE npm --version)"; done; "$W/uv/uv" --version; python3 --version
  echo "Claude Code without Node on PATH: $(PATH=$BASE "$CLAUDE" --version 2>&1 | head -1)"
  echo "in the bare PATH: node=$(PATH=$BASE command -v node || echo none) npx=$(PATH=$BASE command -v npx || echo none) uvx=$(PATH=$BASE command -v uvx || echo none)"
  echo "newest on npm and PyPI now:"; for s in everything filesystem memory sequential-thinking; do echo "  server-$s $(PATH=$W/node24/bin:$BASE npm view $M/server-$s version)"; done
  for s in fetch git time; do echo "  mcp-server-$s $(curl -fsSL https://pypi.org/pypi/mcp-server-$s/json | python3 -c 'import json,sys;print(json.load(sys.stdin)["info"]["version"])')"; done; } 2>&1 | tee "$OUT/versions.txt"

python3 "$HERE/fake_model.py" & SRV=$!; trap 'kill $SRV' EXIT; sleep 1

# --- things the servers work on
mkdir -p "$W/files" "$W/repo" "$W/notarepo"; echo "hello from the lab" >"$W/files/hello.txt"
(cd "$W/repo" && git init -q . && git -c user.name=Lab -c user.email=lab@example.com commit -q --allow-empty -m "the first commit of the lab")

clean() { tr '\n\t' '  ' | sed -e "s#$W#W#g" -e 's/  */ /g' | cut -c1-"${1:-420}"; }
cc() { HOME=$H ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=made-up-not-a-real-key timeout 150 "$CLAUDE" "$@" </dev/null; }
newcase() { NAME=$1; H=$W/h/$NAME; P=$W/p/$NAME; mkdir -p "$H" "$P"; cd "$P"; PATH=$2; export PATH; }   # own home, own folder, own PATH
list() { local t0 t1; t0=$(date +%s%N); cc mcp list >"$W/o" 2>&1; t1=$(date +%s%N); cp "$W/o" "$OUT/raw/$NAME-list$1.txt"; printf '%s%s\t%s\n' "$NAME" "$1" "$(((t1-t0)/1000000)) ms" >>"$OUT/times.tsv"; grep -E "^$SERVER:" "$W/o" | sed 's/.* - //' | clean 200; }
call() { # tool json -> text of the result, with "error:" in front when Claude was told it failed
  printf '{"name":"%s","input":%s}' "$1" "$2" >"$CALL_FILE"; rm -f "$RESULT_FILE" "$TOOLS_FILE"
  cc -p "run the lab call" --allowedTools "mcp__$SERVER" --output-format json >"$OUT/raw/$NAME-call${3:-}.log" 2>&1
  [ -s "$RESULT_FILE" ] || { echo "THE CALL NEVER RAN"; return; }
  cp "$RESULT_FILE" "$OUT/raw/$NAME-call${3:-}.result.json"
  python3 - "$RESULT_FILE" <<'P' | clean
import json, sys
r = json.load(open(sys.argv[1])); c = r["content"]
c = c if isinstance(c, str) else " ".join(b.get("text", "[" + b.get("type", "?") + "]") for b in c or [])
print(("error: " if r["is_error"] else "") + c)
P
}
tools() { python3 - "$TOOLS_FILE" "$SERVER" <<'P'
import json, os, sys
t = json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else {}
m = {k: v for k, v in t.items() if k.startswith(f"mcp__{sys.argv[2]}__")}
print(f"{len(m)}\t{sum(m.values())}")
P
}
own_words() { (HOME=$H timeout 25 "$@" </dev/null) 2>&1 | grep -vE '^\s*$|npm notice' | grep -E 'Error|error|not|missing|Usage|required|deprecat|running' | head -4 | clean 420; }
bindir() { [ "$1" = uvx ] && echo "$W/uv:$BASE" || echo "$W/node$1/bin:$BASE"; }

# --- 1. every official server, README command with the version pinned; the npm ones on Node 20, 22 and 24
printf 'server\truns on\tclaude mcp list\tthe job\tanswer\ttools\tcharacters of tool definitions\twhat the server itself says, if it did not connect\n' >"$OUT/servers.tsv"
job() { # server runs-on tool json expected -- command...
  SERVER=$1; local on=$2 tool=$3 json=$4 want=$5; shift 6
  newcase "$SERVER-$on" "$(bindir "$on")"
  cc mcp add "$SERVER" -- "$@" >"$OUT/raw/$NAME-add.txt" 2>&1
  local s a ok; s=$(list ""); a=$(call "mcp__${SERVER}__$tool" "$json")
  case $a in *"$want"*) ok="OK";; *) ok="NOT OK"; [ "$on" = 20 ] || [ "$on" = 22 ] || fail=1;; esac
  local d=""; case $s in *Connected*) ;; *) d=$(own_words "$@");; esac
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$SERVER" "$on" "$s" "$tool" "$ok: $a" "$(tools)" "$d" | tee -a "$OUT/servers.tsv"
}
WANT_TIME=$(python3 -c 'from datetime import datetime as d;from zoneinfo import ZoneInfo as z;print(d.now(z("Europe/Brussels")).replace(hour=16,minute=30).astimezone(z("Asia/Kolkata")).strftime("T%H:%M"))')
for n in 24 22 20; do
  job everything $n get-sum '{"a":2,"b":3}' "is 5" -- npx -y $EVERYTHING
  job filesystem $n read_text_file "{\"path\":\"$W/files/hello.txt\"}" "hello from the lab" -- npx -y $FILESYSTEM "$W/files"
  job memory $n create_entities '{"entities":[{"name":"Abhi","entityType":"person","observations":["drinks black coffee"]}]}' "drinks black coffee" -- npx -y $MEMORY
  job sequential-thinking $n sequentialthinking '{"thought":"First step","thoughtNumber":1,"totalThoughts":2,"nextThoughtNeeded":true}' '"thoughtNumber":1' -- npx -y $THINKING
done
job fetch uvx fetch '{"url":"https://example.com/"}' "Example Domain" -- uvx $FETCH
job git uvx git_log "{\"repo_path\":\"$W/repo\",\"max_count\":1}" "the first commit of the lab" -- uvx $GIT --repository "$W/repo"
job time uvx convert_time '{"source_timezone":"Europe/Brussels","time":"16:30","target_timezone":"Asia/Kolkata"}' "$WANT_TIME" -- uvx $TIME

# --- 2. do the limits hold? same installs as above
printf 'question\tanswer\n' >"$OUT/limits.tsv"
row() { printf '%s\t%s\n' "$1" "$2" | tee -a "$OUT/limits.tsv"; }
SERVER=filesystem; newcase filesystem-24 "$(bindir 24)"
row "filesystem: which folders may it touch? (we allowed W/files, Claude was started in W/p/filesystem-24)" "$(call mcp__filesystem__list_allowed_directories '{}' -dirs)"
row "filesystem: read a file outside the allowed folder" "$(call mcp__filesystem__read_text_file '{"path":"/etc/hostname"}' -outside)"
SERVER=fetch; newcase fetch-uvx "$(bindir uvx)"
row "fetch: a page on this machine (127.0.0.1)" "$(call mcp__fetch__fetch "{\"url\":\"http://127.0.0.1:$PORT/page.html\"}" -private)"

# --- 3. does the memory survive an update of the server?
printf 'where the memory is kept\tversion before\tremembers in a new session\tversion after\tremembers after the update\tmemory files on the disk before\tafter\n' >"$OUT/memory.tsv"
ver() { find "$H/.npm/_npx" -path '*server-memory/package.json' -exec python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' {} \; 2>/dev/null | sort -u | paste -sd,; }
files() { find "$H" -name 'memory.jsonl*' -printf '%P (%s bytes) ' | sed -E 's#_npx/[0-9a-f]+#_npx/HASH#g'; }
SERVER=memory
for where in default own-file; do
  newcase "memory-update-$where" "$(bindir 24)"; E=(); [ $where = own-file ] && E=(-e "MEMORY_FILE_PATH=$H/memory.jsonl")
  # "before" makes npm install what was the newest on 10 December, so the next start finds an update, as it does for a user
  cc mcp add memory -e npm_config_before=2026-12-10 "${E[@]}" -- npx -y $M/server-memory >"$OUT/raw/$NAME-add.txt" 2>&1; list -before >/dev/null
  call mcp__memory__create_entities '{"entities":[{"name":"Abhi","entityType":"person","observations":["drinks black coffee"]}]}' -write >/dev/null
  a=$(call mcp__memory__read_graph '{}' -read1); v1=$(ver); f1=$(files)
  cc mcp remove memory >>"$OUT/raw/$NAME-add.txt" 2>&1; cc mcp add memory "${E[@]}" -- npx -y $M/server-memory >>"$OUT/raw/$NAME-add.txt" 2>&1; list -after >/dev/null
  b=$(call mcp__memory__read_graph '{}' -read2); v2=$(ver); f2=$(files)
  y() { case $1 in *"black coffee"*) echo yes;; *) echo "NO: $1";; esac; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$where" "$v1" "$(y "$a")" "$v2" "$(y "$b")" "$f1" "$f2" | tee -a "$OUT/memory.tsv"
done

# --- 4. the usual mistakes, what Claude Code says, and the way out
printf 'case\tclaude mcp add said\tclaude mcp list\tclaude mcp get\twhat the server itself says\twith --debug-file\n' >"$OUT/mistakes.tsv"
mistake() { # case path server -- args of "claude mcp add"
  local c=$1 p=$2 add s g d e; SERVER=$3; shift 4; newcase "x-$c" "$p"
  add=$(cc mcp add "$@" 2>&1 | clean 200); s=$(list ""); g=$(cc mcp get "$SERVER" 2>&1 | tee "$OUT/raw/$NAME-get.txt" | grep -iE "status|error|issue|reason|stderr" | clean 300)
  while [ $# -gt 0 ] && [ "$1" != -- ]; do shift; done; shift 2>/dev/null
  if [ $# -gt 0 ]; then d=$(own_words "$@"); fi
  case $s in *Failed*) HOME=$H timeout 60 "$CLAUDE" --debug-file "$OUT/raw/$NAME-debug.txt" mcp list </dev/null >"$OUT/raw/$NAME-debug-screen.txt" 2>&1
    e=$(grep -hiE "stderr|$SERVER.*(error|fail)" "$OUT/raw/$NAME-debug.txt" 2>/dev/null | sed -E 's/^[0-9TZ:. -]+//' | head -4 | clean 420); e=${e:-nothing about it};; *) e="";; esac
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$c" "$add" "${s:-not in the list}" "$g" "${d:-}" "$e" | tee -a "$OUT/mistakes.tsv"
}
N24=$W/node24/bin:$BASE
mistake no-dashes "$N24" memory -- memory npx -y $MEMORY
mistake uvx-missing "$N24" time -- time -- uvx $TIME
mistake nvm-npx-not-found "$BASE" memory -- memory -- npx -y $MEMORY
mistake nvm-full-path-to-npx "$BASE" memory -- memory -- "$W/node24/bin/npx" -y $MEMORY
mistake nvm-fix-path-in-config "$BASE" memory -- memory -e "PATH=$W/node24/bin:$BASE" -- "$W/node24/bin/npx" -y $MEMORY
mistake fetch-from-npm "$N24" fetch -- fetch -- npx -y $M/server-fetch
mistake git-from-npm "$N24" git -- git -- npx -y $M/server-git
mistake time-from-npm "$N24" time -- time -- npx -y $M/server-time
mistake folder-does-not-exist "$N24" filesystem -- filesystem -- npx -y $FILESYSTEM "$W/no-such-folder"
mistake folder-missing-in-command "$N24" filesystem -- filesystem -- npx -y $FILESYSTEM
mistake folder-is-not-a-repo "$W/uv:$BASE" git -- git -- uvx $GIT --repository "$W/notarepo"
mistake old-guide-github "$N24" github -- github -e GITHUB_PERSONAL_ACCESS_TOKEN=made-up -- npx -y $M/server-github@2025.4.8
mistake old-guide-puppeteer "$N24" puppeteer -- puppeteer -e PUPPETEER_SKIP_DOWNLOAD=true -- npx -y $M/server-puppeteer@2025.5.12
mistake old-guide-brave-no-key "$N24" brave -- brave -- npx -y $M/server-brave-search@0.6.2
SERVER=filesystem; newcase x-folder-missing-in-command "$N24"
row "filesystem added without a folder says Connected. And a call?" "$(call mcp__filesystem__list_directory "{\"path\":\"$W/files\"}" -nofolder)"
{ echo "what npm says about the packages in old guides:"; for s in github puppeteer postgres brave-search slack gdrive; do echo "  server-$s: $(npm view $M/server-$s deprecated)"; done; } | tee -a "$OUT/versions.txt"
echo; for f in servers limits memory mistakes; do echo "## $f"; column -t -s$'\t' "$OUT/$f.tsv" | cut -c1-400; done
rm -f "$OUT"/raw/*.log.tmp
exit $fail
