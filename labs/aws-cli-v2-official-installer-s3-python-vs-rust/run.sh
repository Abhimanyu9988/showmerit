#!/usr/bin/env bash
# Runs inside the container check.sh starts. CLIS holds "name=path" pairs; every CLI runs with its default settings
# (AWS_CLI_NATIVE_ROUTER unset) except in the one probe that asks for Rust on purpose.
# Writes to $OUT: run.log, rust.tsv (is Rust inside), parity.tsv + parity/ (same output?), timing.tsv, summary.txt, verdict.txt
set -uo pipefail
exec > >(tee "$OUT/run.log") 2>&1
unset AWS_CLI_NATIVE_ROUTER
declare -A BIN; NAMES=()
for kv in $CLIS; do NAMES+=("${kv%%=*}"); BIN[${kv%%=*}]=${kv#*=}; done
SMALL_N=${SMALL_N:-2000}; LARGE_N=${LARGE_N:-3}; REPS=${REPS:-3}
B="cli-release-lab"; REF=${BIN[pinned]}; START=$(date +%s)

echo "== versions"
echo "   $(aws-emulator -v 2>&1 | head -1)"
for n in "${NAMES[@]}"; do echo "   $n: $("${BIN[$n]}" --version 2>&1 | head -1)"; done
echo "   CPUs: $(nproc) | $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs) | GitHub run: ${GITHUB_RUN_ID:-local} | runner: ${RUNNER_NAME:-local}"
echo "   SMALL_N=$SMALL_N (1 KiB) LARGE_N=$LARGE_N (50 MiB) REPS=$REPS | started $(date -u +%FT%TZ)"

python3 - "$SMALL_N" "$LARGE_N" <<'PY'
import os, sys
n, l = int(sys.argv[1]), int(sys.argv[2])
for d in ("small", "large", "parity/sub"): os.makedirs(f"/tmp/data/{d}", exist_ok=True)
for i in range(n): open(f"/tmp/data/small/f{i:05d}.bin", "wb").write(os.urandom(1024))
for i in range(l): open(f"/tmp/data/large/big{i}.bin", "wb").write(os.urandom(50 * 1024 * 1024))
for name, body in [("a.txt", b"alpha\n"), ("b.txt", b"bravo bravo\n"), ("sub/c.txt", b"charlie\n" * 100)]:
    open(f"/tmp/data/parity/{name}", "wb").write(body)
PY
sumdir() { (cd "$1" 2>/dev/null && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16); }
SRC_SMALL=$(sumdir /tmp/data/small); SRC_LARGE=$(sumdir /tmp/data/large)
"$REF" s3 mb "s3://$B" && "$REF" s3 cp /tmp/data/parity "s3://$B/parity/" --recursive --only-show-errors || { echo "setup failed"; exit 1; }

echo; echo "== 1. IS RUST INSIDE?"
printf 'cli\tversion\tprobe_exit\tprobe_message\tfiles_naming_the_router\trust\n' > "$OUT/rust.tsv"
for n in "${NAMES[@]}"; do
  AWS_CLI_NATIVE_ROUTER=native "${BIN[$n]}" s3 cp "s3://$B/parity/a.txt" - > /tmp/probe.out 2> /tmp/probe.err; ex=$?
  msg=$(tr '\n' ' ' < /tmp/probe.err | cut -c1-200)
  dir=$(dirname "$(readlink -f "${BIN[$n]}")")
  hits=$(grep -rlaF AWS_CLI_NATIVE_ROUTER "$dir" 2>/dev/null | wc -l)
  rust=no; { grep -q "native implementation" /tmp/probe.err || [ "$hits" -gt 0 ]; } && rust=yes
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$("${BIN[$n]}" --version 2>&1 | head -1 | cut -d' ' -f1)" "$ex" "${msg:--}" "$hits" "$rust" | tee -a "$OUT/rust.tsv" | sed 's/^/   /'
done

echo; echo "== 2. SAME OUTPUT AS pinned? (default settings)"
mkdir -p "$OUT/parity"
printf 'cli\tcase\tcommand\texit_pinned\texit\tstdout_same\tstdout_same_except_rate\tstderr_same\n' > "$OUT/parity.tsv"
norate() { sed -E 's#\([0-9.]+ ([KMGT]i?B|Bytes)/s\)#(RATE)#g' "$1"; }
CASES=(
  "s3 ls"
  "s3 ls s3://$B/parity/"
  "s3 ls s3://$B/parity/ --recursive"
  "s3 ls s3://$B/parity/ --recursive --human-readable --summarize"
  "s3 cp s3://$B/parity/a.txt got"
  "s3 cp s3://$B/parity/a.txt -"
  "s3 cp s3://$B/parity/missing.txt got"
  "s3 ls s3://no-such-bucket-cli-release-lab/"
  "s3 cp /tmp/data/parity/nothing-here.txt s3://$B/x.txt"
  "s3 sync /tmp/data/parity s3://$B/parity-dry/ --dryrun"
  "s3 cp s3://$B/parity/a.txt s3://$B/parity-copy/a.txt"
  "s3 mv s3://$B/parity-copy/a.txt s3://$B/parity-copy/moved.txt"
  "s3 rm s3://$B/parity-copy/moved.txt"
)
for n in "${NAMES[@]}"; do
  i=0
  for c in "${CASES[@]}"; do
    i=$((i+1)); f="$OUT/parity/p$i"
    rm -rf /tmp/pout; mkdir -p /tmp/pout
    (cd /tmp/pout && "${BIN[$n]}" $c > "$f.$n.out" 2> "$f.$n.err"); ex=$?; echo "$ex" > "$f.$n.exit"
    [ -f /tmp/pout/got ] && echo "--- file got, sha256 $(sha256sum /tmp/pout/got | cut -c1-16)" >> "$f.$n.out"
    [ "$n" = pinned ] && continue
    cmp -s "$f.pinned.out" "$f.$n.out" && so=yes || so=no
    [ "$(norate "$f.pinned.out")" = "$(norate "$f.$n.out")" ] && sr=yes || sr=no
    cmp -s "$f.pinned.err" "$f.$n.err" && se=yes || se=no
    printf '%s\tp%s\taws %s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$i" "$c" "$(cat "$f.pinned.exit")" "$ex" "$so" "$sr" "$se" >> "$OUT/parity.tsv"
  done
done
column -t -s $'\t' "$OUT/parity.tsv" | sed 's/^/   /'

echo; echo "== 3. TIMING (seconds of one command; every download checked by sha256)"
printf 'round\tcli\top\tseconds\texit\tcheck\n' > "$OUT/timing.tsv"
timed() {   # timed <round> <cli> <op> <expected> <command...>
  local rd=$1 n=$2 op=$3 want=$4; shift 4
  local t0 t1 ex got=- ok=ok s
  t0=$(date +%s.%N); "${BIN[$n]}" "$@" > /tmp/timed.out 2> /tmp/timed.err; ex=$?; t1=$(date +%s.%N)
  case $op in
    ls|ls_tiny)    got="lines=$(wc -l < /tmp/timed.out)";;
    cp_down_small) got="sha=$(sumdir /tmp/out/small)";;
    sync_down)     got="sha=$(sumdir /tmp/out/sync)";;
    sync_again)    got="copied=$(grep -c '^download:' /tmp/timed.out)";;
    cp_down_large) got="sha=$(sumdir /tmp/out/large)";;
    cp_up_small|cp_up_large) got="objects=$("$REF" s3 ls "s3://$B/$P/${op#cp_up_}/" --recursive | wc -l)";;
    rm)            got="left=$("$REF" s3 ls "s3://$B/$P/" --recursive 2>/dev/null | wc -l)";;
  esac
  [ "$got" = "$want" ] || ok="MISMATCH($got want $want)"
  s=$(python3 -c "print(f'{$t1-$t0:.2f}')")
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$rd" "$n" "$op" "$s" "$ex" "$ok" | tee -a "$OUT/timing.tsv" | sed 's/^/   /'
  [ "$ex" = 0 ] || head -c 400 /tmp/timed.err | head -3 | sed 's/^/      stderr: /'
}
K=${#NAMES[@]}
for rd in $(seq 1 "$REPS"); do
  [ $(( $(date +%s) - START )) -gt 1080 ] && { echo "   stopping before round $rd: 18 minutes used"; break; }
  for j in $(seq 0 $((K-1))); do
    n=${NAMES[$(( (j + rd - 1) % K ))]}
    P="$n-r$rd"; rm -rf /tmp/out; mkdir -p /tmp/out
    timed "$rd" "$n" ls_tiny       "lines=3"          s3 ls "s3://$B/parity/"
    timed "$rd" "$n" cp_up_small   "objects=$SMALL_N" s3 cp /tmp/data/small "s3://$B/$P/small/" --recursive --only-show-errors
    timed "$rd" "$n" ls            "lines=$SMALL_N"   s3 ls "s3://$B/$P/small/" --recursive
    timed "$rd" "$n" cp_down_small "sha=$SRC_SMALL"   s3 cp "s3://$B/$P/small/" /tmp/out/small --recursive --only-show-errors
    timed "$rd" "$n" sync_down     "sha=$SRC_SMALL"   s3 sync "s3://$B/$P/small/" /tmp/out/sync
    timed "$rd" "$n" sync_again    "copied=0"         s3 sync "s3://$B/$P/small/" /tmp/out/sync
    timed "$rd" "$n" cp_up_large   "objects=$LARGE_N" s3 cp /tmp/data/large "s3://$B/$P/large/" --recursive --only-show-errors
    timed "$rd" "$n" cp_down_large "sha=$SRC_LARGE"   s3 cp "s3://$B/$P/large/" /tmp/out/large --recursive --only-show-errors
    timed "$rd" "$n" rm            "left=0"           s3 rm "s3://$B/$P/" --recursive --only-show-errors
  done
done

echo; echo "== SUMMARY (median seconds over rounds with exit 0 and check ok)"
python3 - "$OUT" "${NAMES[@]}" <<'PY' | tee "$OUT/summary.txt"
import csv, statistics, sys
out, names = sys.argv[1], sys.argv[2:]
rows = list(csv.DictReader(open(f"{out}/timing.tsv"), delimiter="\t"))
print(f"   {'op':<14}" + "".join(f"{n:>9}" for n in names) + "".join(f"{'pinned/' + n:>16}" for n in names[1:]))
for op in dict.fromkeys(r["op"] for r in rows):
    m = {}
    for n in names:
        good = [float(r["seconds"]) for r in rows if r["op"] == op and r["cli"] == n and r["exit"] == "0" and r["check"] == "ok"]
        m[n] = statistics.median(good) if good else None
    f = lambda v: f"{v:.2f}" if v is not None else "-"
    ratio = lambda n: f"{m['pinned'] / m[n]:.2f}x" if m["pinned"] and m[n] else "-"
    print(f"   {op:<14}" + "".join(f"{f(m[n]):>9}" for n in names) + "".join(f"{ratio(n):>16}" for n in names[1:]))
PY

# The lines both runs must agree on (no times in here)
python3 - "$OUT" <<'PY' | tee "$OUT/verdict.txt"
import csv, sys
out = sys.argv[1]
rd = lambda f: list(csv.DictReader(open(f"{out}/{f}"), delimiter="\t"))
print("== VERDICT")
for r in rd("rust.tsv"): print(f"   {r['cli']}: {r['version']} | Rust inside: {r['rust']} | forced-Rust probe exit {r['probe_exit']}")
p = rd("parity.tsv")
for n in dict.fromkeys(r["cli"] for r in p):
    mine = [r for r in p if r["cli"] == n]
    diff = [r["case"] for r in mine if r["exit"] != r["exit_pinned"] or r["stdout_same_except_rate"] != "yes" or r["stderr_same"] != "yes"]
    print(f"   {n} against pinned: {len(mine) - len(diff)} of {len(mine)} commands the same, rate figure aside | different: {' '.join(diff) or 'none'}")
t = rd("timing.tsv")
bad = [r for r in t if r["exit"] != "0" or r["check"] != "ok"]
print(f"   timed commands that passed their check: {len(t) - len(bad)} of {len(t)}")
PY
"$REF" s3 rb "s3://$B" --force >/dev/null 2>&1
echo "== done $(date -u +%FT%TZ), $(( $(date +%s) - START )) s"
