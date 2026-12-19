#!/usr/bin/env bash
# Lab: labs/aws-emulator-s3-limits-retested (run by lab-docker.yml on push).
# Runs inside the container check.sh starts, with AWS Emulator on 127.0.0.1:9297 and its client settings exported.
# Retests four reports of AWS Emulator refusing writes at a size or count cap that Amazon S3 and SQS do not have, each
# with the reporter's own sizes and commands, then past them:
#   #67 S3 PutObject of 16 MiB or more refused with HTTP 413     https://github.com/aws/aws-emulator/issues/67
#   #73 S3 PutObject refused past 64 MiB per bucket / 128 MiB     https://github.com/aws/aws-emulator/issues/73
#   #30 S3 limit of 1,000 objects per bucket                      https://github.com/aws/aws-emulator/issues/30
#   #74 SQS OverLimit past 1,000 messages or 8 MiB per queue      https://github.com/aws/aws-emulator/issues/74
# Every call is AWS CLI v2 with default config. Each row of $OUT/results.tsv is one call (or one batch of calls, named
# as such) with its exit code and the first line of its error, or what was read back. Each case starts from an emulator
# with no buckets or queues left over from the case before (removed with rb --force / delete-queue).
set -uo pipefail
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
START=$(date +%s)
MiB=1048576
SUF=$(head -c3 /dev/urandom | od -An -tx1 | tr -d ' \n')
printf 'case\tissue\tcall\tamount\texit\tdetail\n' > "$OUT/results.tsv"
rec() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >> "$OUT/results.tsv"; printf '   %-5s %-4s %-44s %-22s exit %-3s %s\n' "$@"; }
firsterr() { grep -v -e '^[[:space:]]*$' "$1" | head -1 | cut -c1-300; }
rss() { local p; p=$(pgrep -x aws-emulator | head -1); [ -n "$p" ] && echo "$(( $(ps -o rss= -p "$p") / 1024 )) MiB" || echo "process not found"; }
sha() { sha256sum "$1" | cut -c1-16; }
elapsed() { echo $(( $(date +%s) - START )); }

echo "== versions and settings"
aws-emulator -v 2>&1 | sed 's/^/   /'
echo "   $(aws --version 2>&1)"
echo "   CPUs: $(nproc) | memory: $(free -m | awk '/^Mem:/{print $2" MiB"}') | GitHub run: ${GITHUB_RUN_ID:-local} | runner: ${RUNNER_NAME:-local}"
echo "   emulator options (aws-emulator --help; is there any size or count setting?):"
aws-emulator --help 2>&1 | grep -E '^[[:space:]]+-' | sed 's/^/     /'
echo "   options naming a limit, size or count: $(aws-emulator --help 2>&1 | grep -c -i -E 'limit|max|size|count|quota|bytes|objects|messages')"
echo "   emulator memory (RSS) at start: $(rss)"
echo "   started $(date -u +%FT%TZ), suffix $SUF"

mkdir -p /tmp/d
head -c $((16*MiB-4096)) /dev/urandom > /tmp/d/under16
head -c $((16*MiB-1))    /dev/urandom > /tmp/d/16m-1
head -c $((16*MiB))      /dev/urandom > /tmp/d/16m
head -c $((20*MiB))      /dev/urandom > /tmp/d/20m
head -c $((64*MiB))      /dev/urandom > /tmp/d/64m
head -c $((100*MiB))     /dev/urandom > /tmp/d/100m
head -c 15728640         /dev/urandom > /tmp/d/f15     # 15 MiB, the size in #73

put() {   # put <case> <issue> <bucket> <key> <file> <label>: one PutObject, then read it back and compare
  local c=$1 i=$2 b=$3 k=$4 f=$5 l=$6 ex det
  aws s3api put-object --bucket "$b" --key "$k" --body "$f" --output text --query ETag > /tmp/put.out 2> /tmp/put.err; ex=$?
  if [ "$ex" = 0 ]; then
    rm -f /tmp/got; aws s3api get-object --bucket "$b" --key "$k" /tmp/got > /dev/null 2> /tmp/get.err
    if [ -f /tmp/got ] && [ "$(sha /tmp/got)" = "$(sha "$f")" ]; then det="stored; read back $(stat -c %s /tmp/got) bytes, sha256 matches"
    else det="stored, but read-back failed or differs: $(firsterr /tmp/get.err)"; fi
  else det=$(firsterr /tmp/put.err); fi
  rec "$c" "$i" "put-object $b/$k" "$l" "$ex" "$det"
  return "$ex"
}

# ---------- #67: one PutObject of 16 MiB or more ----------
echo; echo "== #67 S3 PutObject body size (one request each; the issue: 16 MiB - 4,096 bytes stored, 16 MiB refused with 413)"
B67="s67-$SUF"; aws s3api create-bucket --bucket "$B67" > /dev/null 2>&1; rec 67 67 "create-bucket $B67" - $? -
put 67 67 "$B67" under16 /tmp/d/under16 "16,773,120 bytes"
put 67 67 "$B67" 16m-1   /tmp/d/16m-1   "16,777,215 bytes (16 MiB - 1)"
# a refused body has come back two ways (HTTP 413, or a connection error reported as "SSL validation failed"), so
# each size from 16 MiB up is tried three times and every try is recorded
for t in 1 2 3; do
  put 67 67 "$B67" 16m  /tmp/d/16m  "16,777,216 bytes (16 MiB) try $t"
  put 67 67 "$B67" 20m  /tmp/d/20m  "20 MiB try $t"
  put 67 67 "$B67" 64m  /tmp/d/64m  "64 MiB try $t"
  put 67 67 "$B67" 100m /tmp/d/100m "100 MiB try $t"
done
# what the client saw on one refused 20 MiB PutObject: status lines and errors from --debug (no headers or keys)
aws --debug s3api put-object --bucket "$B67" --key 20m-debug --body /tmp/d/20m > /dev/null 2> /tmp/debug.err; ex=$?
grep -E "Response headers|status code|HTTP/1.1 [0-9]|413|Too Large|reset|Broken pipe|EOF|SSLError|ConnectionClosed|Exception" /tmp/debug.err \
  | grep -v -i -E "authorization|credential|signature|x-amz-security|token" | cut -c1-300 | head -40 > "$OUT/debug-20m.txt"
rec 67 67 "put-object --debug $B67/20m-debug" "20 MiB" "$ex" "$(grep -c '' "$OUT/debug-20m.txt") debug lines saved to debug-20m.txt; 413 seen in them: $(grep -q 413 "$OUT/debug-20m.txt" && echo yes || echo no)"
# Where exactly is the edge? AWS CLI 2.38 sends PutObject bodies with a CRC checksum in an aws-chunked trailer by
# default (AWS_REQUEST_CHECKSUM_CALCULATION=when_supported), which adds framing bytes on the wire;
# when_required sends the plain body. Headers of one stored upload in each mode (only these header names are kept):
for mode in when_supported when_required; do
  AWS_REQUEST_CHECKSUM_CALCULATION=$mode aws --debug s3api put-object --bucket "$B67" --key "hdr-$mode" --body /tmp/d/under16 > /dev/null 2> /tmp/hdr.err; ex=$?
  h=$(grep -o -E "'(Content-Length|Content-Encoding|Transfer-Encoding|x-amz-decoded-content-length|x-amz-trailer|x-amz-sdk-checksum-algorithm|x-amz-content-sha256)': b?'[^']*'" /tmp/hdr.err | sort -u | tr '\n' ' ')
  echo "checksum $mode: $h" >> "$OUT/headers-16773120.txt"
  rec 67b 67 "put-object --debug, checksum $mode" "16,773,120 bytes" "$ex" "${h:-no headers found}"
done
# Both modes: 16 MiB - 1 and 16 MiB, then a binary search for the largest body stored (one attempt per call,
# AWS_MAX_ATTEMPTS=1, so a refusal is not retried). Bodies are prefixes of the same random file.
for mode in when_supported when_required; do
  AWS_REQUEST_CHECKSUM_CALCULATION=$mode put 67b 67 "$B67" "m1-$mode" /tmp/d/16m-1 "16,777,215 bytes, checksum $mode"
  AWS_REQUEST_CHECKSUM_CALCULATION=$mode put 67b 67 "$B67" "m0-$mode" /tmp/d/16m   "16,777,216 bytes, checksum $mode"
  lo=16773120; hi=$((16*MiB+4096)); steps=0
  head -c "$lo" /tmp/d/100m > /tmp/d/probe
  AWS_MAX_ATTEMPTS=1 AWS_REQUEST_CHECKSUM_CALCULATION=$mode aws s3api put-object --bucket "$B67" --key probe --body /tmp/d/probe > /dev/null 2>&1; okl=$?
  head -c "$hi" /tmp/d/100m > /tmp/d/probe
  AWS_MAX_ATTEMPTS=1 AWS_REQUEST_CHECKSUM_CALCULATION=$mode aws s3api put-object --bucket "$B67" --key probe --body /tmp/d/probe > /dev/null 2>&1; okh=$?
  if [ "$okl" = 0 ] && [ "$okh" != 0 ]; then
    while [ $((hi-lo)) -gt 1 ]; do
      mid=$(( (lo+hi)/2 )); steps=$((steps+1)); head -c "$mid" /tmp/d/100m > /tmp/d/probe
      if AWS_MAX_ATTEMPTS=1 AWS_REQUEST_CHECKSUM_CALCULATION=$mode aws s3api put-object --bucket "$B67" --key probe --body /tmp/d/probe > /dev/null 2>&1; then lo=$mid; else hi=$mid; fi
    done
    rec 67b 67 "binary search, checksum $mode" "$steps steps" 0 "largest body stored $lo bytes; smallest refused $hi bytes (16 MiB = 16777216)"
  else
    rec 67b 67 "binary search, checksum $mode" "-" 1 "skipped: $lo bytes exit $okl, $hi bytes exit $okh (needs stored and refused)"
  fi
done
# contrast: the high-level command splits the same 64 MiB file into multipart parts (8 MiB by default)
aws s3 cp /tmp/d/64m "s3://$B67/cp64m" --only-show-errors > /dev/null 2> /tmp/cp.err; ex=$?
rm -f /tmp/got; aws s3 cp "s3://$B67/cp64m" /tmp/got --only-show-errors > /dev/null 2>&1
if [ "$ex" = 0 ] && [ -f /tmp/got ] && [ "$(sha /tmp/got)" = "$(sha /tmp/d/64m)" ]; then det="stored as multipart; read back, sha256 matches"; else det=$(firsterr /tmp/cp.err); fi
rec 67 67 "s3 cp $B67/cp64m (multipart)" "64 MiB" "$ex" "$det"
echo "   emulator memory (RSS) after #67: $(rss)"
aws s3 rb "s3://$B67" --force > /dev/null 2>&1; rec 67 67 "rb --force $B67" - $? -

# ---------- #73: bytes per bucket and in total ----------
echo; echo "== #73 S3 bytes per bucket and in total (the issue: the 5th 15 MiB object in one bucket refused past 64 MiB; then demo-three/obj1 refused past 128 MiB in total)"
for b in one two three; do aws s3api create-bucket --bucket "demo-$b-$SUF" > /dev/null 2>&1; rec 73 73 "create-bucket demo-$b-$SUF" - $? -; done
for n in 1 2 3 4 5; do put 73 73 "demo-one-$SUF" "obj$n" /tmp/d/f15 "15 MiB, bucket total $((n*15)) MiB"; done
T=75
for b in two three; do for n in 1 2 3 4; do T=$((T+15)); put 73 73 "demo-$b-$SUF" "obj$n" /tmp/d/f15 "15 MiB, all buckets ${T} MiB"; done; done
# past the issue: keep adding 15 MiB objects to one more bucket, up to 60 objects (900 MiB in it, 1,095 MiB in all),
# stop at a refusal
BL="s73-ladder-$SUF"; aws s3api create-bucket --bucket "$BL" > /dev/null 2>&1; rec 73 73 "create-bucket $BL" - $? -
for n in $(seq 1 60); do
  T=$((T+15))
  put 73+ 73 "$BL" "obj$n" /tmp/d/f15 "bucket $((n*15)) MiB, all ${T} MiB" || break
  [ "$(elapsed)" -gt 900 ] && { echo "   stopping the ladder: 15 minutes used"; break; }
done
for b in "demo-one-$SUF" "demo-two-$SUF" "demo-three-$SUF" "$BL"; do
  s=$(aws s3 ls "s3://$b" --recursive --summarize 2>&1 | awk '/Total Objects/{o=$3} /Total Size/{z=$3} END{print o" objects, "z" bytes"}')
  rec 73 73 "s3 ls --summarize $b" "-" 0 "$s"
done
echo "   emulator memory (RSS) after #73: $(rss)"
for b in "demo-one-$SUF" "demo-two-$SUF" "demo-three-$SUF" "$BL"; do aws s3 rb "s3://$b" --force > /dev/null 2>&1; done
rec 73 73 "rb --force (4 buckets)" - 0 -

# ---------- #30: objects per bucket, paging and batch delete ----------
echo; echo "== #30 S3 object count (the issue: write 1,001 refused once a bucket holds 1,000; S3 pages and batches are 1,000 items)"
python3 - <<'PY'
import os
for d, n in (("a", 1001), ("b", 9000), ("c", 15000)):
    os.makedirs(f"/tmp/d/{d}", exist_ok=True)
    for i in range(n):
        open(f"/tmp/d/{d}/query{i:05d}", "wb").write(os.urandom(100))
PY
TOT=0
for d in a b c; do
  b="s30-$d-$SUF"; n=$(find /tmp/d/$d -type f | wc -l); TOT=$((TOT+n))
  aws s3api create-bucket --bucket "$b" > /dev/null 2>&1
  t0=$(date +%s.%N)
  aws s3 cp /tmp/d/$d "s3://$b/prefix/" --recursive --only-show-errors > /dev/null 2> /tmp/cp.err; ex=$?
  t1=$(date +%s.%N)
  got=$(aws s3 ls "s3://$b/prefix/" --recursive 2>/dev/null | wc -l); fails=$(grep -c '^upload failed' /tmp/cp.err)
  det="$got of $n stored; $fails uploads failed; $(python3 -c "print(f'{$t1-$t0:.1f}')") s"; [ "$fails" -gt 0 ] && det="$det; first error: $(firsterr /tmp/cp.err)"
  rec 30 30 "s3 cp --recursive into $b" "$n objects (all ${TOT})" "$ex" "$det"
done
A="s30-a-$SUF"
aws s3api list-objects-v2 --bucket "$A" --no-paginate --output json > /tmp/p1.json 2> /tmp/l.err; ex=$?
read -r kc tr tok <<<"$(python3 -c "import json; d=json.load(open('/tmp/p1.json')); print(d.get('KeyCount'), d.get('IsTruncated'), d.get('NextContinuationToken') or '-')" 2>/dev/null)"
rec 30 30 "list-objects-v2 page 1 ($A)" "1,001 in bucket" "$ex" "KeyCount=$kc IsTruncated=$tr NextContinuationToken=$([ "${tok:--}" = - ] && echo none || echo present)"
if [ "${tok:--}" != - ]; then
  aws s3api list-objects-v2 --bucket "$A" --no-paginate --continuation-token "$tok" --output json > /tmp/p2.json 2> /tmp/l.err; ex=$?
  kc2=$(python3 -c "import json; d=json.load(open('/tmp/p2.json')); print(d.get('KeyCount'), 'IsTruncated=' + str(d.get('IsTruncated')))" 2>/dev/null)
  rec 30 30 "list-objects-v2 page 2 (continuation token)" "-" "$ex" "KeyCount=$kc2"
fi
python3 -c "import json; d=json.load(open('/tmp/p1.json')); print(json.dumps({'Objects': [{'Key': o['Key']} for o in d.get('Contents', [])[:1000]], 'Quiet': False}))" > /tmp/del.json 2>/dev/null
aws s3api delete-objects --bucket "$A" --delete file:///tmp/del.json --output json > /tmp/del.out 2> /tmp/del.err; ex=$?
dd=$(python3 -c "import json; d=json.load(open('/tmp/del.out')); print('Deleted=%d Errors=%d' % (len(d.get('Deleted', [])), len(d.get('Errors', []))))" 2>/dev/null || firsterr /tmp/del.err)
left=$(aws s3 ls "s3://$A/prefix/" --recursive 2>/dev/null | wc -l)
rec 30 30 "delete-objects (one request)" "$(python3 -c "import json; print(len(json.load(open('/tmp/del.json'))['Objects']))" 2>/dev/null) keys" "$ex" "$dd; $left left in bucket"
echo "   emulator memory (RSS) after #30: $(rss)"
for d in a b c; do aws s3 rb "s3://s30-$d-$SUF" --force > /dev/null 2>&1; done
rec 30 30 "rb --force (3 buckets)" - 0 -

# ---------- #74: SQS backlog ----------
echo; echo "== #74 SQS messages kept in a queue (the issue: batch 101 of 10 refused with OverLimit; message 33 of 256,001 bytes refused past 8 MiB; 32 MiB across queues in the source)"
Q=$(aws sqs create-queue --queue-name "backlog-$SUF" --query QueueUrl --output text 2>/tmp/q.err); rec 74 74 "create-queue backlog-$SUF" - $? "${Q:-$(firsterr /tmp/q.err)}"
python3 -c 'import json; print(json.dumps([{"Id": f"m{i}", "MessageBody": "x"} for i in range(10)]))' > /tmp/entries.json
ok=0; first=""
for i in $(seq 1 300); do
  if aws sqs send-message-batch --queue-url "$Q" --entries file:///tmp/entries.json --output json > /tmp/sb.out 2> /tmp/sb.err && \
     [ "$(python3 -c "import json; print(len(json.load(open('/tmp/sb.out')).get('Failed', [])))" 2>/dev/null)" = 0 ]; then ok=$((ok+1))
  else first="batch $i: $(firsterr /tmp/sb.err)$(python3 -c "import json; f=json.load(open('/tmp/sb.out')).get('Failed', []); print(' Failed:', f[0] if f else '')" 2>/dev/null)"; break; fi
  [ "$i" = 101 ] && rec 74 74 "send-message-batch x101 (the issue's count)" "1,010 messages" 0 "batches 1-101 accepted"
done
rec 74 74 "send-message-batch, up to 300 batches" "$((ok*10)) messages sent" "$([ -z "$first" ] && echo 0 || echo 1)" "${first:-all $ok batches accepted, none refused}"
# past that: batches 301 to 1,001 (to 10,010 messages), eight at a time to save time; each batch's result is kept
if [ -z "$first" ]; then
  mkdir -p /tmp/sb; export Q
  seq 301 1001 | xargs -P 8 -I{} sh -c 'aws sqs send-message-batch --queue-url "$Q" --entries file:///tmp/entries.json --output json > /tmp/sb/{}.out 2> /tmp/sb/{}.err; echo $? > /tmp/sb/{}.exit'
  okp=$(python3 - <<'PY'
import json, glob
ok = 0
for f in glob.glob("/tmp/sb/*.out"):
    try:
        d = json.load(open(f)); ok += len(d.get("Successful", []))
    except Exception:
        pass
print(ok)
PY
)
  bad=$(grep -L '^0$' /tmp/sb/*.exit 2>/dev/null | wc -l); fe=$(cat /tmp/sb/*.err 2>/dev/null | grep -v '^[[:space:]]*$' | sort | uniq -c | sort -rn | head -1 | cut -c1-300)
  nq=$(aws sqs get-queue-attributes --queue-url "$Q" --attribute-names ApproximateNumberOfMessages --query Attributes.ApproximateNumberOfMessages --output text 2>&1)
  rec 74 74 "send-message-batch 301-1001, 8 in parallel" "$okp of 7,010 messages accepted" "$([ "$bad" = 0 ] && echo 0 || echo 1)" "$bad batches failed; ApproximateNumberOfMessages=$nq${fe:+; most common error: $fe}"
fi
n=$(aws sqs get-queue-attributes --queue-url "$Q" --attribute-names ApproximateNumberOfMessages --query Attributes.ApproximateNumberOfMessages --output text 2>&1)
rec 74 74 "get-queue-attributes backlog" - $? "ApproximateNumberOfMessages=$n"
m=$(aws sqs receive-message --queue-url "$Q" --max-number-of-messages 10 --query 'length(Messages)' --output text 2>&1)
rec 74 74 "receive-message (max 10)" - $? "received $m"
python3 -c "print('y' * 256000)" > /tmp/big.txt    # 256,001 bytes with the newline, as in the issue
okb=0; firstb=""; NQ=0
# five queues, so that 32 per queue (the issue's 8 MiB) would still pass the 32 MiB across queues in the source;
# a refusal in one queue moves on to the next
for qn in bigmsgs bigmsgs2 bigmsgs3 bigmsgs4 bigmsgs5; do
  NQ=$((NQ+1)); firstb=""
  QB=$(aws sqs create-queue --queue-name "$qn-$SUF" --query QueueUrl --output text 2>/dev/null)
  okq=0
  for i in $(seq 1 40); do
    if aws sqs send-message --queue-url "$QB" --message-body file:///tmp/big.txt > /dev/null 2> /tmp/sm.err; then okq=$((okq+1)); okb=$((okb+1))
    else firstb="$qn message $i: $(firsterr /tmp/sm.err)"; break; fi
  done
  nb=$(aws sqs get-queue-attributes --queue-url "$QB" --attribute-names ApproximateNumberOfMessages --query Attributes.ApproximateNumberOfMessages --output text 2>&1)
  rec 74 74 "send-message x40 into $qn" "$okq of 40 x 256,001 B" "$([ "$okq" = 40 ] && echo 0 || echo 1)" "ApproximateNumberOfMessages=$nb; all queues $(python3 -c "print(f'{$okb*256001/1048576:.1f}')") MiB${firstb:+; $firstb}"
done
echo "   emulator memory (RSS) after #74: $(rss)"
for u in $(aws sqs list-queues --query 'QueueUrls[]' --output text 2>/dev/null); do aws sqs delete-queue --queue-url "$u" > /dev/null 2>&1; done
rec 74 74 "delete-queue (all)" - 0 -

echo; echo "== RESULTS"; column -t -s $'\t' "$OUT/results.tsv" | cut -c1-260 | sed 's/^/   /'
echo; echo "== emulator still healthy at the end: $(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --cacert "$AWS_CA_BUNDLE" https://127.0.0.1:9297/__admin/health)"
echo "== done $(date -u +%FT%TZ), $(elapsed) s"
