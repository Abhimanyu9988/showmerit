#!/usr/bin/env bash
# Lab: labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python (run by lab-docker.yml on push).
# Runs inside the container check.sh starts, with AWS Emulator on 127.0.0.1:9297 and its client settings exported,
# and AWSBIN pointing at the AWS CLI v2 Rust developer-preview build. One binary, one bucket, one data set; the only
# thing that changes between the two paths is AWS_CLI_NATIVE_ROUTER (python = the existing Python code, native = the
# new Rust code, which exits 255 if a command isn't supported on it yet; unset = auto, the default: Rust when available,
# else Python). Config is left at its defaults.
#   1. Parity: the same small `aws s3` commands on both paths; stdout, stderr and exit codes saved and compared.
#   2. Timing: an `ls` of the 3-entry parity prefix (mostly start-up cost), then SMALL_N small files and LARGE_N 50 MiB files through cp up, ls, cp down, sync down, sync again
#      (nothing to copy), cp up and down of the large files, rm; REPS rounds, path order alternating each round,
#      every download checked against the source by sha256. Results go to $OUT/timing.tsv and $OUT/parity.tsv.
set -uo pipefail
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
AWS=${AWSBIN:?AWSBIN not set}
SMALL_N=${SMALL_N:-2000}; LARGE_N=${LARGE_N:-3}; REPS=${REPS:-3}
SUF=$(head -c3 /dev/urandom | od -An -tx1 | tr -d ' \n')
B="rust-preview-$SUF"
START=$(date +%s)

echo "== versions and settings"
echo "   $(aws-emulator -v 2>&1 | head -1)"
echo "   AWSBIN=$AWS"
for r in python native; do v=$(AWS_CLI_NATIVE_ROUTER=$r "$AWS" --version 2>&1); echo "   AWS_CLI_NATIVE_ROUTER=$r aws --version: exit $? | $(echo "$v" | head -1)"; done
v=$("$AWS" --version 2>&1); echo "   AWS_CLI_NATIVE_ROUTER unset (auto) aws --version: exit $? | $(echo "$v" | head -1)"
echo "   s3.preferred_transfer_client: '$("$AWS" configure get s3.preferred_transfer_client 2>/dev/null)' (empty = default)"
echo "   client settings exported by check.sh:"
for v in AWS_ENDPOINT_URL AWS_CA_BUNDLE AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE AWS_REGION AWS_DISABLE_HOST_PREFIX_INJECTION AWS_EC2_METADATA_DISABLED; do echo "     $v=${!v:-<not set>}"; done
echo "   CPUs: $(nproc) | $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs) | GitHub run: ${GITHUB_RUN_ID:-local} | runner: ${RUNNER_NAME:-local}"
echo "   SMALL_N=$SMALL_N (1 KiB each) LARGE_N=$LARGE_N (50 MiB each) REPS=$REPS bucket=$B"
echo "   started $(date -u +%FT%TZ)"

# Data: random bytes, made once, used by both paths
python3 - "$SMALL_N" "$LARGE_N" <<'PY'
import os, sys
n, l = int(sys.argv[1]), int(sys.argv[2])
os.makedirs("/tmp/data/small", exist_ok=True); os.makedirs("/tmp/data/large", exist_ok=True); os.makedirs("/tmp/data/parity", exist_ok=True)
for i in range(n):
    open(f"/tmp/data/small/f{i:05d}.bin", "wb").write(os.urandom(1024))
for i in range(l):
    open(f"/tmp/data/large/big{i}.bin", "wb").write(os.urandom(50 * 1024 * 1024))
for name, body in [("a.txt", b"alpha\n"), ("b.txt", b"bravo bravo\n"), ("sub/c.txt", b"charlie\n" * 100)]:
    os.makedirs(os.path.dirname(f"/tmp/data/parity/{name}"), exist_ok=True); open(f"/tmp/data/parity/{name}", "wb").write(body)
PY
sumdir() { (cd "$1" 2>/dev/null && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16); }
SRC_SMALL=$(sumdir /tmp/data/small); SRC_LARGE=$(sumdir /tmp/data/large)
echo "   source trees: small $(find /tmp/data/small -type f | wc -l) files sha=$SRC_SMALL | large $(find /tmp/data/large -type f | wc -l) files sha=$SRC_LARGE"

echo; echo "== setup (python path)"
AWS_CLI_NATIVE_ROUTER=python "$AWS" s3 mb "s3://$B" 2>&1 | sed 's/^/   /'
AWS_CLI_NATIVE_ROUTER=python "$AWS" s3 cp /tmp/data/parity "s3://$B/parity/" --recursive --only-show-errors 2>&1 | sed 's/^/   /'
echo "   parity objects: $(AWS_CLI_NATIVE_ROUTER=python "$AWS" s3 ls "s3://$B/parity/" --recursive | wc -l)"

# ---------- 1. parity ----------
echo; echo "== PARITY: same command, both paths (stdout/stderr/exit saved in parity/)"
mkdir -p "$OUT/parity"
printf 'case\tcommand\tpython_exit\tnative_exit\tstdout_same\tstdout_same_except_rate\tstderr_same\n' > "$OUT/parity.tsv"
# the progress line carries the measured transfer rate, e.g. "(1.9 KiB/s)"; this masks only that figure
norate() { sed -E 's#\([0-9.]+ ([KMGT]i?B|Bytes)/s\)#(RATE)#g' "$1"; }
pcase() {
  local id=$1; shift
  local cmd="$*"
  for r in python native; do
    rm -rf /tmp/pout; mkdir -p /tmp/pout
    (cd /tmp/pout && AWS_CLI_NATIVE_ROUTER=$r eval "\"$AWS\" $cmd" > "$OUT/parity/$id.$r.out" 2> "$OUT/parity/$id.$r.err"); echo $? > "$OUT/parity/$id.$r.exit"
    # the output file a download wrote, if any, joins stdout for the comparison
    [ -f /tmp/pout/got ] && { echo "--- file got, sha256 $(sha256sum /tmp/pout/got | cut -c1-16)" >> "$OUT/parity/$id.$r.out"; }
  done
  local pe ne so se
  pe=$(cat "$OUT/parity/$id.python.exit"); ne=$(cat "$OUT/parity/$id.native.exit")
  cmp -s "$OUT/parity/$id.python.out" "$OUT/parity/$id.native.out" && so=yes || so=no
  cmp -s "$OUT/parity/$id.python.err" "$OUT/parity/$id.native.err" && se=yes || se=no
  local sr; [ "$(norate "$OUT/parity/$id.python.out")" = "$(norate "$OUT/parity/$id.native.out")" ] && sr=yes || sr=no
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "aws $cmd" "$pe" "$ne" "$so" "$sr" "$se" >> "$OUT/parity.tsv"
  echo "   [$id] aws $cmd"
  echo "        exit python=$pe native=$ne | stdout same: $so | same apart from the transfer-rate figure: $sr | stderr same: $se"
  if [ "$so" = no ]; then diff "$OUT/parity/$id.python.out" "$OUT/parity/$id.native.out" | head -6 | sed 's/^/        stdout diff: /'; fi
  if [ "$se" = no ]; then
    head -c 300 "$OUT/parity/$id.python.err" | head -3 | sed 's/^/        python stderr: /'
    head -c 300 "$OUT/parity/$id.native.err" | head -3 | sed 's/^/        native stderr: /'
  fi
}
pcase p1 "s3 ls"
pcase p2 "s3 ls s3://$B/parity/"
pcase p3 "s3 ls s3://$B/parity/ --recursive"
pcase p4 "s3 ls s3://$B/parity/ --recursive --human-readable --summarize"
pcase p5 "s3 cp s3://$B/parity/a.txt got"
pcase p6 "s3 cp s3://$B/parity/a.txt -"
pcase p7 "s3 cp s3://$B/parity/missing.txt got"
pcase p8 "s3 ls s3://no-such-bucket-$SUF/"
pcase p9 "s3 cp /tmp/data/parity/nothing-here.txt s3://$B/x.txt"
pcase p10 "s3 sync /tmp/data/parity s3://$B/parity-dry/ --dryrun"
pcase p11 "s3 cp s3://$B/parity/a.txt s3://$B/parity-copy/a.txt"
pcase p12 "s3 rm s3://$B/parity-copy/a.txt"

echo; echo "== DEFAULT ROUTER: the commands above with AWS_CLI_NATIVE_ROUTER unset (auto: Rust when available, else Python)"
printf 'case\tcommand\tauto_exit\tstdout_same_as_python\tsame_except_rate\n' > "$OUT/auto.tsv"
acase() {
  local id=$1; shift
  rm -rf /tmp/pout; mkdir -p /tmp/pout
  (cd /tmp/pout && env -u AWS_CLI_NATIVE_ROUTER bash -c "\"$AWS\" $*" > "$OUT/parity/$id.auto.out" 2> "$OUT/parity/$id.auto.err"); local ex=$?
  local so; cmp -s "$OUT/parity/$id.python.out" "$OUT/parity/$id.auto.out" && so=yes || so=no
  local sr; [ "$(norate "$OUT/parity/$id.python.out")" = "$(norate "$OUT/parity/$id.auto.out")" ] && sr=yes || sr=no
  printf '%s\t%s\t%s\t%s\t%s\n' "$id" "aws $*" "$ex" "$so" "$sr" >> "$OUT/auto.tsv"
  echo "   [$id] aws $* -> exit $ex | stdout same as python path: $so | same apart from the transfer-rate figure: $sr"
}
acase p6 "s3 cp s3://$B/parity/a.txt -"
acase p11 "s3 cp s3://$B/parity/a.txt s3://$B/parity-copy/a.txt"
acase p12 "s3 rm s3://$B/parity-copy/a.txt"

# ---------- 2. timing ----------
echo; echo "== TIMING (seconds, wall clock of one command; downloads checked against the source by sha256)"
printf 'round\tpath\top\tseconds\texit\tcheck\n' > "$OUT/timing.tsv"
timed() {   # timed <round> <path> <op> <expected check> <command...>
  local rd=$1 r=$2 op=$3 want=$4; shift 4
  local t0 t1 ex got
  t0=$(date +%s.%N)
  if [ "$r" = auto ]; then env -u AWS_CLI_NATIVE_ROUTER "$AWS" "$@" > /tmp/timed.out 2> /tmp/timed.err; ex=$?
  else AWS_CLI_NATIVE_ROUTER=$r "$AWS" "$@" > /tmp/timed.out 2> /tmp/timed.err; ex=$?; fi
  t1=$(date +%s.%N)
  case $op in
    ls|ls_tiny)     got="lines=$(wc -l < /tmp/timed.out)";;
    cp_down_small)  got="sha=$(sumdir /tmp/out/small)";;
    sync_down)      got="sha=$(sumdir /tmp/out/sync)";;
    sync_again)     got="copied=$(grep -c '^download:' /tmp/timed.out)";;
    cp_down_large)  got="sha=$(sumdir /tmp/out/large)";;
    rm)             got="left=$(AWS_CLI_NATIVE_ROUTER=python "$AWS" s3 ls "s3://$B/$P/" --recursive 2>/dev/null | wc -l)";;
    *)              got="-";;
  esac
  local ok=ok; [ "$want" != "-" ] && [ "$got" != "$want" ] && ok="MISMATCH($got want $want)"
  local s; s=$(python3 -c "print(f'{$t1-$t0:.2f}')")
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$rd" "$r" "$op" "$s" "$ex" "$ok" >> "$OUT/timing.tsv"
  printf '   round %s %-6s %-14s %7ss exit %s %s\n' "$rd" "$r" "$op" "$s" "$ex" "$ok"
  [ "$ex" = 0 ] || head -c 400 /tmp/timed.err | head -3 | sed 's/^/      stderr: /'
}
for rd in $(seq 1 "$REPS"); do
  if [ $(( $(date +%s) - START )) -gt 1080 ]; then echo "   stopping before round $rd: 18 minutes used (job limit)"; break; fi
  case $((rd % 3)) in 1) order="python native auto";; 2) order="native auto python";; 0) order="auto python native";; esac
  for r in $order; do
    P="$r-r$rd"; rm -rf /tmp/out; mkdir -p /tmp/out
    timed "$rd" "$r" ls_tiny       "lines=3"                s3 ls "s3://$B/parity/"
    timed "$rd" "$r" cp_up_small   -                        s3 cp /tmp/data/small "s3://$B/$P/small/" --recursive --only-show-errors
    timed "$rd" "$r" ls            "lines=$SMALL_N"          s3 ls "s3://$B/$P/small/" --recursive
    timed "$rd" "$r" cp_down_small "sha=$SRC_SMALL"          s3 cp "s3://$B/$P/small/" /tmp/out/small --recursive --only-show-errors
    timed "$rd" "$r" sync_down     "sha=$SRC_SMALL"          s3 sync "s3://$B/$P/small/" /tmp/out/sync
    timed "$rd" "$r" sync_again    "copied=0"                s3 sync "s3://$B/$P/small/" /tmp/out/sync
    timed "$rd" "$r" cp_up_large   -                        s3 cp /tmp/data/large "s3://$B/$P/large/" --recursive --only-show-errors
    timed "$rd" "$r" cp_down_large "sha=$SRC_LARGE"          s3 cp "s3://$B/$P/large/" /tmp/out/large --recursive --only-show-errors
    timed "$rd" "$r" rm            "left=0"                  s3 rm "s3://$B/$P/" --recursive --only-show-errors
  done
done
rm -rf /tmp/out

echo; echo "== SUMMARY (median seconds over rounds with exit 0 and check ok)"
python3 - "$OUT/timing.tsv" <<'PY' | tee "$OUT/summary.txt"
import csv, statistics, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
ops = list(dict.fromkeys(r["op"] for r in rows))
print(f"   {'op':<14} {'python':>8} {'native':>8} {'auto':>8} {'python/native':>14}  rounds ok (py, nat, auto)  all rounds python | native | auto")
for op in ops:
    m, n, allv = {}, {}, {}
    for p in ("python", "native", "auto"):
        good = [float(r["seconds"]) for r in rows if r["op"] == op and r["path"] == p and r["exit"] == "0" and r["check"] == "ok"]
        allv[p] = " ".join(r["seconds"] + ("" if r["exit"] == "0" and r["check"] == "ok" else "*") for r in rows if r["op"] == op and r["path"] == p)
        n[p] = len(good); m[p] = statistics.median(good) if good else None
    ratio = f"{m['python']/m['native']:.2f}x" if m["python"] and m["native"] else "-"
    fmt = lambda v: f"{v:.2f}" if v is not None else "-"
    print(f"   {op:<14} {fmt(m['python']):>8} {fmt(m['native']):>8} {fmt(m['auto']):>8} {ratio:>14}  {n['python']}, {n['native']}, {n['auto']:<19} {allv['python']} | {allv['native']} | {allv['auto']}")
print("   (* = non-zero exit or failed check, left out of the median)")
PY

echo; echo "== PARITY TABLE"; column -t -s $'\t' "$OUT/parity.tsv" | sed 's/^/   /'
echo; echo "== cleanup"
AWS_CLI_NATIVE_ROUTER=python "$AWS" s3 rb "s3://$B" --force 2>&1 | tail -2 | sed 's/^/   /'
echo "   bucket left: $(AWS_CLI_NATIVE_ROUTER=python "$AWS" s3api head-bucket --bucket "$B" >/dev/null 2>&1 && echo yes || echo no)"
echo; echo "== done $(date -u +%FT%TZ), $(( $(date +%s) - START )) s"
