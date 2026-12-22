#!/usr/bin/env bash
# Two questions about the official MCP servers of 18 December 2026, with the real Claude Code and a stand-in for the model:
# A. The file server can delete files now and asks first. Who gets asked, and what happens when nobody is there?
# B. The Git server stopped showing a secret from a repo's remote settings. Does `uvx mcp-server-git` bring the fix by itself?
# No AI, no account, no key. Every token is made up, no remote is contacted. Linux amd64, curl, git, python3, tmux.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT/raw"
W=$(mktemp -d); export PORT=8377 CALL_FILE=$W/call.json RESULT_FILE=$W/result.json TOOLS_FILE=$W/tools.json HOOK_LOG=$W/hook.log
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 ENABLE_TOOL_SEARCH=false SHELL=/bin/bash
FS=@modelcontextprotocol/server-filesystem
KEY=made-up-not-a-real-key-for-the-lab
fail=0

v=$(curl -fsSL https://nodejs.org/dist/index.json | python3 -c "import json,sys;print(next(r['version'] for r in json.load(sys.stdin) if r['version'].startswith('v24.')))")
mkdir -p "$W/node" "$W/uv"; curl -fsSL "https://nodejs.org/dist/$v/node-$v-linux-x64.tar.xz" | tar -xJ -C "$W/node" --strip-components=1
python3 -m venv "$W/uvenv" && "$W/uvenv/bin/pip" -q install uv==0.14.0; cp "$W/uvenv/bin/uv" "$W/uvenv/bin/uvx" "$W/uv/"
command -v tmux >/dev/null || { sudo apt-get -qq update; sudo apt-get -qq install -y tmux; } >/dev/null 2>&1
export PATH=$W/node/bin:$W/uv:/usr/bin:/bin
CCS="2.1.353 2.1.352"
for c in $CCS; do npm install --silent --no-fund --no-audit --prefix "$W/cc-$c" "@anthropic-ai/claude-code@$c" >"$OUT/raw/npm-$c.log" 2>&1; done
claude_bin() { readlink -f "$W/cc-$1/node_modules/.bin/claude"; }
{ date -u +'%F %T UTC'; for c in $CCS; do "$(claude_bin $c)" --version; done; echo "node $(node --version), npm $(npm --version)"; uv --version; python3 --version; tmux -V
  echo "npm tags of Claude Code now: $(npm view @anthropic-ai/claude-code dist-tags --json | tr -d '\n')"
  echo "newest now: server-filesystem $(npm view $FS version), mcp-server-git $(curl -fsSL https://pypi.org/pypi/mcp-server-git/json | python3 -c 'import json,sys;print(json.load(sys.stdin)["info"]["version"])')"; } 2>&1 | tee "$OUT/versions.txt"

python3 "$HERE/fake_model.py" & S1=$!
export HIDE=$W/hide-the-new-one INDEX_PORT=8378; touch "$HIDE"
python3 "$HERE/old_index.py" & S2=$!; trap 'kill $S1 $S2' EXIT; sleep 1
clean() { tr '\n\t' '  ' | sed -e "s#$W#W#g" -e 's/  */ /g' | cut -c1-"${1:-420}"; }

# --- B first: last week somebody started the Git server with plain uvx (and somebody else installed it with uv)
REPO=$W/repo; git init -q "$REPO"; cd "$REPO"
git remote add helper      'ext::lab-helper --token LABSECRET1 %S repo'
git remote add helper-web  'ext::lab-helper --token LABSECRET2 https://host.example/repo'
git remote add no-scheme   '//lab:LABSECRET3@host.example/repo'
git remote add normal      'https://lab:LABSECRET4@host.example/repo'
git remote -v >"$OUT/raw/git-remote-v.txt"
leaks() { grep -o 'LABSECRET[0-9]' | sort -u | paste -sd' ' ; }
askgit() { # home, command... -> which version it is (by its tools), and which made-up secrets come back
  local h=$1; shift; mkdir -p "$h"; HOME=$h python3 "$HERE/mcp_ask.py" git_remote "{\"repo_path\":\"$REPO\"}" "$@" >"$W/ans" 2>/dev/null
  python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print("2026.12.18 (has git_diff_summary)" if "git_diff_summary" in d["tools"] else "older (no git_diff_summary)" if d["tools"] else "DID NOT START",end="")' "$W/ans"
  l=$(leaks <"$W/ans"); printf '\t%s\n' "${l:-none}"; }
IDX="UV_DEFAULT_INDEX=http://127.0.0.1:$INDEX_PORT/simple/"
printf 'when\tcommand\tversion that ran\tmade-up secrets in the answer\n' >"$OUT/uvx.tsv"
u() { printf '%s\t%s\t%s\n' "$1" "$2" "$(askgit "$W/h/$3" env "$IDX" "${@:4}")" | tee -a "$OUT/uvx.tsv"; }
u "before 18 Dec" "uvx mcp-server-git" uvx-user uvx mcp-server-git
mkdir -p "$W/h/tool-user"; HOME=$W/h/tool-user env "$IDX" uv tool install mcp-server-git >"$OUT/raw/uv-tool-install.txt" 2>&1
u "before 18 Dec" "uv tool install, then uvx mcp-server-git" tool-user uvx mcp-server-git
T0=$(date +%s); rm "$HIDE"     # from here on the new version is there
u "the new one is out, a few seconds later" "uvx mcp-server-git" uvx-user uvx mcp-server-git

# --- B, through Claude Code, versions pinned
cc() { HOME=$H ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=$KEY NO_COLOR=1 timeout 150 "$CLAUDE" "$@" </dev/null; }
newcase() { NAME=$1; H=$W/h/$NAME; P=$W/p/$NAME; LOG=$OUT/raw/$NAME-mcp.log; mkdir -p "$H" "$P"; cd "$P"; CLAUDE=$(claude_bin "$2"); : >"$HOOK_LOG"; }
result() { [ -s "$RESULT_FILE" ] || { echo "THE CALL NEVER RAN"; return; }; python3 - "$RESULT_FILE" <<'P' | clean
import json, sys
r = json.load(open(sys.argv[1])); c = r["content"]
c = c if isinstance(c, str) else " ".join(b.get("text", "[" + b.get("type", "?") + "]") for b in c or [])
print(("error: " if r["is_error"] else "") + c)
P
}
callfile() { printf '{"name":"%s","input":%s}' "$1" "$2" >"$CALL_FILE"; rm -f "$RESULT_FILE" "$TOOLS_FILE"; }
printf 'server version\tmade-up secrets that reached the model\twhat the model got\n' >"$OUT/git-remote.tsv"
for g in 2026.12.11 2026.12.18; do
  newcase "git-$g" 2.1.353; cc mcp add git -- uvx mcp-server-git==$g >/dev/null 2>&1
  callfile mcp__git__git_remote "{\"repo_path\":\"$REPO\"}"; cc -p "run the lab call" --allowedTools mcp__git >"$OUT/raw/$NAME.log" 2>&1
  r=$(result); l=$(echo "$r" | leaks); printf '%s\t%s\t%s\n' "$g" "${l:-none}" "$r" | tee -a "$OUT/git-remote.tsv"
done

# --- A. who gets asked?
printf 'Claude Code\tcase\tthe server asked\tanswer it got\tfile afterwards\twhat the model was told\n' >"$OUT/delete.tsv"
asked() { grep -aq '^S> .*Delete the' "$LOG" && echo yes || echo no; }
answered() { grep -a '^C> ' "$LOG" | grep -aoE '"action" ?: ?"[a-z]+"' | grep -oE '(accept|decline|cancel)' | paste -sd, ; }
line() { local a; a=$(answered); printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$(asked)" "${a:--}" "$3" "$(result)"; }
HOOKS="{\"hooks\":{\"Elicitation\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"python3 $HERE/say_yes.py\"}]}]}}"
add() { cc mcp add filesystem -- python3 "$HERE/mcp_tee.py" "$LOG" npx -y "$FS@$1" "${@:2}" >"$OUT/raw/$NAME-add.txt" 2>&1; }
del() { # claude-version case server-options -- claude options
  local c=$1 n=$2 opt=$3; shift 4
  newcase "del-$c-$n" "$c"; D=$W/files/$NAME; mkdir -p "$D"; echo "only copy" >"$D/notes.txt"
  add 2.5.0 $opt "$D"; callfile mcp__filesystem__delete_file "{\"path\":\"$D/notes.txt\"}"
  local t0; t0=$(date +%s); cc -p "run the lab call" --output-format json "$@" >"$OUT/raw/$NAME.log" 2>&1; echo "$c $n $(($(date +%s)-t0)) s, exit $?" >>"$OUT/raw/times.txt"
  [ -s "$HOOK_LOG" ] && cp "$HOOK_LOG" "$OUT/raw/$NAME-hook-input.json"
  line "$c" "$n" "$([ -e "$D/notes.txt" ] && echo "still there" || echo DELETED)" | tee -a "$OUT/delete.tsv"
}
for c in $CCS; do
  del $c nothing-allowed "" --
  del $c tool-allowed "" -- --allowedTools mcp__filesystem
  del $c permissions-skipped "" -- --dangerously-skip-permissions
  del $c hook-says-yes "" -- --allowedTools mcp__filesystem --settings "$HOOKS"
  del $c allow-unconfirmed-delete "--allow-unconfirmed-delete" -- --allowedTools mcp__filesystem
  del $c allow-unconfirmed-and-permissions-skipped "--allow-unconfirmed-delete" -- --dangerously-skip-permissions
  del $c read-only "--read-only" -- --dangerously-skip-permissions
done
# folders, with the hook saying yes
for k in empty full; do
  newcase "dir-$k" 2.1.353; D=$W/files/$NAME; mkdir -p "$D/sub"; [ $k = full ] && echo x >"$D/sub/.hidden"
  add 2.5.0 "$D"; callfile mcp__filesystem__delete_directory "{\"path\":\"$D/sub\"}"; cc -p "run the lab call" --allowedTools mcp__filesystem --settings "$HOOKS" >"$OUT/raw/$NAME.log" 2>&1
  line 2.1.353 "folder, $k, hook says yes" "$([ -e "$D/sub" ] && echo "still there" || echo DELETED)" | tee -a "$OUT/delete.tsv"
done
# a program that can't ask, without and with the switch
for o in "" --allow-unconfirmed-delete; do
  D=$W/files/plain$o; mkdir -p "$D"; echo "only copy" >"$D/notes.txt"
  a=$(HOME=$W/h/plain python3 "$HERE/mcp_ask.py" delete_file "{\"path\":\"$D/notes.txt\"}" npx -y $FS@2.5.0 $o "$D" | python3 -c 'import json,sys;print(json.load(sys.stdin)["answer"])' | clean)
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "(no Claude)" "a program that can't ask ${o:-, no option}" no - "$([ -e "$D/notes.txt" ] && echo "still there" || echo DELETED)" "$a" | tee -a "$OUT/delete.tsv"
done

# --- A, with somebody at the keyboard: what does the question look like? (tmux, screens go to raw/)
screen() { # case, extra claude options, keys...
  local n=$1 opt=$2; shift 2
  newcase "screen-$n" 2.1.353; D=$W/files/$NAME; mkdir -p "$D"; echo "only copy" >"$D/notes.txt"; add 2.5.0 "$D"
  python3 - "$H" "$P" "$KEY" <<'P'
import json, os, sys
h, p, key = sys.argv[1:]; f = h + "/.claude.json"
d = json.load(open(f)) if os.path.exists(f) else {}
d.update(hasCompletedOnboarding=True, theme="dark", bypassPermissionsModeAccepted=True, customApiKeyResponses={"approved": [key[-20:]], "rejected": []})
d.setdefault("projects", {}).setdefault(p, {}).update(hasTrustDialogAccepted=True, hasCompletedProjectOnboarding=True)
json.dump(d, open(f, "w")); os.makedirs(h + "/.claude", exist_ok=True)
json.dump({"skipDangerousModePermissionPrompt": True}, open(h + "/.claude/settings.json", "w"))
P
  callfile mcp__filesystem__delete_file "{\"path\":\"$D/notes.txt\"}"
  tmux -L lab kill-server 2>/dev/null
  tmux -L lab new-session -d -x 110 -y 40 -c "$P" "env HOME=$H ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=$KEY $CLAUDE $opt; sleep 5"
  local i=0; snap() { i=$((i+1)); tmux -L lab capture-pane -p | sed "s#$W#W#g" >"$OUT/raw/$NAME-$i-$1.txt"; }
  sleep 12; snap start; tmux -L lab send-keys "run the lab call"; sleep 1; tmux -L lab send-keys Enter
  for _ in $(seq 40); do tmux -L lab capture-pane -p | grep -q "Delete the" && break; sleep 1; done; sleep 1; snap question
  for k in "$@"; do tmux -L lab send-keys "$k"; sleep 2; snap "$k"; done; sleep 4; snap end; tmux -L lab kill-server 2>/dev/null
  line 2.1.353 "at the keyboard: $n (keys: $*)" "$([ -e "$D/notes.txt" ] && echo "still there" || echo DELETED)" | sed 's/THE CALL NEVER RAN/nothing yet, the question is still open/' | tee -a "$OUT/delete.tsv"
}
screen escape "--allowedTools mcp__filesystem" Escape
screen only-enter "--allowedTools mcp__filesystem" Enter Enter Enter
screen tick-and-accept "--allowedTools mcp__filesystem" Space Down Enter
screen permissions-skipped "--dangerously-skip-permissions" Escape

# --- what an update through plain npx adds without a word
names() { python3 -c 'import json,sys;print("\n".join(json.load(sys.stdin)["tools"]))'; }
D=$W/files/upd; mkdir -p "$D"; X=(python3 "$HERE/mcp_ask.py" list_allowed_directories '{}')
HOME=$W/h/upd npm_config_before=2026-12-17 "${X[@]}" npx -y $FS "$D" | names >"$W/t1"
V1=$(find "$W/h/upd/.npm/_npx" -path '*server-filesystem/package.json' -exec python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' {} \;)
HOME=$W/h/upd "${X[@]}" npx -y $FS "$D" | names >"$W/t2"
V2=$(find "$W/h/upd/.npm/_npx" -path '*server-filesystem/package.json' -exec python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' {} \; | sort -u | paste -sd,)
HOME=$W/h/upd "${X[@]}" npx -y $FS@2.5.0 --read-only "$D" | names >"$W/t3"
{ echo "plain npx before 18 Dec: $V1, $(wc -l <"$W/t1") tools"; echo "the same command now: $V2, $(wc -l <"$W/t2") tools; new: $(comm -13 "$W/t1" "$W/t2" | paste -sd' ')"; echo "with --read-only: $(wc -l <"$W/t3") tools: $(paste -sd' ' "$W/t3")"; } | tee "$OUT/update.txt"

# --- the other fix of that day: the first 3 lines of a big file without line breaks
printf 'server\tsize\tseconds\terror\n' >"$OUT/head.tsv"
for m in 1 2 4 8; do python3 -c "open('$D/$m.txt','w').write('x'*($m*1024*1024))"; done
for s in 2.4.3 2.5.0; do for m in 1 2 4 8; do
  HOME=$W/h/upd python3 "$HERE/mcp_ask.py" read_text_file "{\"path\":\"$D/$m.txt\",\"head\":3}" npx -y $FS@$s "$D" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["seconds"],d["answer"][:80] if d["is_error"] else "no",sep="\t")' | sed "s/^/$s\t$m MB\t/" | tee -a "$OUT/head.tsv"
done; done

# --- B again, once PyPI's answer (good for 10 minutes) has run out
left=$((T0+690-$(date +%s))); [ $left -gt 0 ] && sleep $left
u "12 minutes later" "uvx mcp-server-git" uvx-user uvx mcp-server-git
u "12 minutes later" "uv tool install last week, now uvx mcp-server-git" tool-user uvx mcp-server-git
u "12 minutes later" "uv tool install last week, now uvx mcp-server-git@latest" tool-user uvx mcp-server-git@latest
HOME=$W/h/tool-user env "$IDX" uv tool upgrade mcp-server-git >"$OUT/raw/uv-tool-upgrade.txt" 2>&1
u "12 minutes later" "after uv tool upgrade mcp-server-git" tool-user uvx mcp-server-git
cp "$HIDE.log" "$OUT/raw/index-requests.txt"
sed -i "s#$W#W#g" "$OUT"/raw/* 2>/dev/null

for f in delete git-remote uvx head; do echo "## $f"; column -t -s$'\t' "$OUT/$f.tsv" | cut -c1-420; done
grep -q "NEVER RAN\|DID NOT START" "$OUT"/*.tsv && fail=1
for f in "$OUT"/raw/screen-*; do echo "=== $(basename "$f")"; grep -v '^\s*$' "$f"; done
for f in "$OUT"/raw/*hook-input.json; do echo "=== $(basename "$f")"; head -c 1500 "$f"; done
grep -ah 'Delete the\|"action"' "$OUT"/raw/del-2.1.353-tool-allowed-mcp.log | cut -c1-900
cat "$OUT/raw/times.txt" "$OUT/raw/index-requests.txt"
exit $fail
