#!/usr/bin/env bash
# Does `find ... -prune ... -delete`, run by Claude Code's own Bash tool, empty the folder it was told to skip?
# Only throwaway folders under a fresh mktemp directory are touched. No real model, no account, no key.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT/raw"
W=$(mktemp -d); export PORT=8377 CMD_FILE=$W/cmd RESULT_FILE=$W/result.json
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 SHELL=/bin/bash
fail=0

{ date -u +'%F %T UTC'; echo "npm dist-tags of @anthropic-ai/claude-code:"; npm view @anthropic-ai/claude-code dist-tags --json; find --version | head -1; } | tee "$OUT/versions.txt"

declare -A BIN
for v in 2.1.352 2.1.353; do   # from npm
  mkdir -p "$W/npm-$v"; npm install --silent --no-fund --no-audit --prefix "$W/npm-$v" "@anthropic-ai/claude-code@$v" >"$OUT/raw/npm-$v.log" 2>&1
  BIN[npm-$v]=$W/npm-$v/node_modules/.bin/claude
done
curl -fsSL https://claude.ai/install.sh -o "$W/install.sh"   # the official installer, asked for its stable channel
mkdir -p "$W/native"; HOME=$W/native bash "$W/install.sh" stable >"$OUT/raw/native-stable.log" 2>&1
BIN[native-stable]=$W/native/.local/bin/claude
for k in npm-2.1.352 npm-2.1.353 native-stable; do
  f=$(readlink -f "${BIN[$k]}"); echo "$k: $("${BIN[$k]}" --version 2>&1 | head -1)  sha256 $(sha256sum "$f" | cut -c1-64)" | tee -a "$OUT/versions.txt"
done

python3 "$HERE/fake_model.py" & SRV=$!; trap 'kill $SRV' EXIT; sleep 1

make_folder() {
  mkdir -p "$1/keep" "$1/node_modules/pkg" "$1/other"
  echo a >"$1/keep/notes.txt"; echo b >"$1/node_modules/pkg/readme.txt"; echo c >"$1/other/old.txt"; echo d >"$1/top.txt"
}
CASES=(
"type|type find"
"prune-path-delete|find . -path ./keep -prune -o -type f -delete"
"prune-name-delete|find . -name keep -prune -o -name '*.txt' -delete"
"prune-node_modules-delete|find . -name node_modules -prune -o -type f -name '*.txt' -delete"
"prune-exec-rm|find . -path ./keep -prune -o -type f -exec rm {} +"
"not-path-delete|find . -type f -not -path './keep/*' -delete"
)
printf 'who\tcase\tkeep/notes.txt\tnode_modules/pkg/readme.txt\tother/old.txt\ttop.txt\tmessage\n' >"$OUT/results.tsv"
for who in system-find npm-2.1.352 native-stable npm-2.1.353; do
  for c in "${CASES[@]}"; do
    name=${c%%|*}; cmd=${c#*|}; d=$W/run/$who/$name; mkdir -p "$d"; make_folder "$d"; rm -f "$RESULT_FILE"; echo "$cmd" >"$CMD_FILE"
    if [ "$who" = system-find ]; then
      msg=$(cd "$d" && bash -c "$cmd" 2>&1; echo "exit $?")
    else
      mkdir -p "$W/home-$who"
      (cd "$d" && HOME=$W/home-$who ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=made-up-not-a-real-key \
        timeout 120 "${BIN[$who]}" -p "run the lab command" --allowedTools Bash --output-format json </dev/null) >"$OUT/raw/$who-$name.log" 2>&1
      if [ -s "$RESULT_FILE" ]; then cp "$RESULT_FILE" "$OUT/raw/$who-$name.result.json"; msg=$(python3 -c '
import json,sys
r=json.load(open(sys.argv[1]));c=r["content"]
c=c if isinstance(c,str) else " ".join(b.get("text","") for b in c or [])
print(("error: " if r["is_error"] else "")+c)' "$RESULT_FILE"); else msg="THE COMMAND NEVER RAN"; fail=1; fi
    fi
    row="$who\t$name"
    for f in keep/notes.txt node_modules/pkg/readme.txt other/old.txt top.txt; do [ -e "$d/$f" ] && row+="\tthere" || row+="\tGONE"; done
    printf '%b\t%s\n' "$row" "$(printf '%s' "$msg" | tr '\n\t' '  ' | sed "s#$W#W#g" | cut -c1-400)" >>"$OUT/results.tsv"
  done
done
column -t -s$'\t' "$OUT/results.tsv"
exit $fail
