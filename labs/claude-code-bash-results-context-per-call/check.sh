#!/usr/bin/env bash
# Did a Claude Code update make Bash results bigger? The same seven Bash commands, the same files, on several Claude Code
# versions side by side, once with the defaults and once with BASH_MAX_OUTPUT_LENGTH=8000. Claude Code and Bash are real;
# the model is a stand-in on this machine (stand_in.py) that asks for the same commands every time: no AI, no account,
# no key. It records every request Claude Code sends, so we can count what each Bash result adds to the context.
# Linux amd64, Python 3; Node.js 24 is downloaded by the script. About 10 minutes.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT"
W=$(mktemp -d /tmp/lab.XXXXXX); export PORT=8378; fail=0
PKG=@anthropic-ai/claude-code

# --- tools, pinned. The versions the reports name, the one just before 2.1.346, and today's stable and latest.
v=$(curl -fsSL https://nodejs.org/dist/index.json | python3 -c "import json,sys;print(next(r['version'] for r in json.load(sys.stdin) if r['version'].startswith('v24.')))")
mkdir -p "$W/node"; curl -fsSL "https://nodejs.org/dist/$v/node-$v-linux-x64.tar.xz" | tar -xJ -C "$W/node" --strip-components=1
export PATH=$W/node/bin:/usr/local/bin:/usr/bin:/bin
TAGS=$(npm view $PKG dist-tags --json | tr -d '\n ')
STABLE=$(npm view $PKG@stable version); LATEST=$(npm view $PKG@latest version)
VERSIONS=$(printf '%s\n' 2.1.339 2.1.345 2.1.346 2.1.349 2.1.351 "$STABLE" "$LATEST" | sort -t. -k1,1n -k2,2n -k3,3n -u)
for c in $VERSIONS; do npm install --silent --no-fund --no-audit --prefix "$W/cc-$c" "$PKG@$c" >/dev/null 2>&1; done
python3 -m venv "$W/count" && "$W/count/bin/pip" -q install tiktoken==0.12.0
{ date -u +'%F %T UTC'; echo "node $(node --version)"; echo "npm dist-tags now: $TAGS"
  for c in $VERSIONS; do printf '%s: ' "$c"; "$W/cc-$c/node_modules/.bin/claude" --version 2>&1 | head -1 || true; done
  "$W/count/bin/pip" list 2>/dev/null | grep tiktoken; } | tee "$OUT/versions.txt"
for c in $VERSIONS; do grep -q "^$c: $c (Claude Code)" "$OUT/versions.txt" || { echo "Claude Code $c did not install or start"; fail=1; }; done

# --- the same files in every project folder
fixture() { # folder
  mkdir -p "$1" && cd "$1" || return 1
  python3 -c "
for i in range(1, 557): print(f'line {i:04d}: the same words on every line of this file, which is about 50 KB long. abcdefghij')" >big.txt
  python3 -c "
for i in range(1, 201): print(f'setting_{i:03d} = {i}')" >app.conf
  git init -q . && git add app.conf && git -c user.name=Lab -c user.email=lab@example.com commit -q -m first
  python3 -c "
for i in range(1, 201): print(f'setting_{i:03d} = {i * 10 if i % 5 == 0 else i}')" >app.conf
  cd - >/dev/null
}
# --- the script the stand-in plays, the same for every version
STEPS=$(python3 -c '
import json
c = ["seq 1 5000",
     "cat big.txt",
     "git --no-pager diff",
     "echo to stdout; echo to stderr >&2; ls /no/such/folder",
     "sleep 12 && echo slept 12 seconds",
     "echo after the slow command",
     "echo last step"]
print(json.dumps([["Bash", {"command": x, "description": "Lab step " + str(i + 1)}] for i, x in enumerate(c)]))')
export STEPS

run() { # case, version, extra settings (VAR=value ...)
  local name=$1 cc=$2; shift 2
  local d=$W/c/$name; mkdir -p "$d/home" "$d/req"; fixture "$d/proj"
  REQ_DIR=$d/req python3 "$HERE/stand_in.py" & local srv=$!; sleep 1
  (cd "$d/proj" && env -i PATH="$PATH" HOME="$d/home" SHELL=/bin/bash ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT ANTHROPIC_API_KEY=made-up-not-a-real-key \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 "$@" \
    timeout 300 "$W/cc-$cc/node_modules/.bin/claude" -p "run the lab" --model claude-opus-5-5 --allowedTools Bash </dev/null >"$d/out.txt" 2>&1); local code=$?
  kill $srv; wait $srv 2>/dev/null
  "$W/count/bin/python" "$HERE/count.py" "$name" "$cc" "$d/req" "$OUT" || fail=1
  local got; got=$(awk -F'\t' -v c="$name" '$1 == c' "$OUT/results.tsv" | wc -l)
  [ "$got" = 7 ] || { echo "$name: $got of 7 Bash results"; fail=1; }
  printf '%s\texit %s\t%s\n' "$name" "$code" "$(head -c 200 "$d/out.txt" | tr '\n' ' ')" >>"$OUT/screen.tsv"
  { echo "===== $name"; python3 "$HERE/transcript_check.py" "$d/home/.claude/projects"; } >>"$OUT/transcript-check-each.txt"
}

for c in $VERSIONS; do
  run "default-$c" "$c"
  run "cap-8000-$c" "$c" BASH_MAX_OUTPUT_LENGTH=8000
done
# the reader's check, run on every default transcript together, as it would be on a machine that updated over time
python3 "$HERE/transcript_check.py" $(for c in $VERSIONS; do echo "$W/c/default-$c/home/.claude/projects"; done) | tee "$OUT/transcript-check.txt"

# --- one line per case
python3 - "$OUT" <<'P'
import csv, sys
from collections import defaultdict
out = sys.argv[1]
res, req = defaultdict(dict), defaultdict(list)
for r in csv.DictReader(open(f"{out}/results.tsv"), delimiter="\t"):
    res[r["case"]][int(r["step"])] = int(r["characters of the result sent to the model"])
for r in csv.DictReader(open(f"{out}/requests.tsv"), delimiter="\t"):
    req[r["case"]].append(r)
with open(f"{out}/summary.tsv", "w") as o:
    o.write("case\tversion\tseq 1 5000\tcat big.txt\tgit diff\tstderr and error\tsleep 12\tafter the slow command\tlast step\tall Bash results"
            "\tmain requests\tlast request: messages characters\treminder blocks\tall requests: tokens (estimate)\n")
    for case, steps in res.items():
        rs = req[case]
        o.write("\t".join(map(str, [case, rs[0]["version"], *[steps.get(i, "") for i in range(7)], sum(steps.values()), len(rs),
                rs[-1]["messages: characters"], sum(int(r["new reminder blocks"]) for r in rs),
                sum(int(r["tokens of the whole request (estimate)"]) for r in rs)])) + "\n")
P
echo; column -t -s$'\t' "$OUT/summary.tsv" 2>/dev/null || cat "$OUT/summary.tsv"; echo; cat "$OUT/screen.tsv"
exit $fail
