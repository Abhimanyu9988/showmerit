#!/usr/bin/env bash
# Runs inside a test container (client or client-ns). The same calls for every case:
#   curl the health URL, S3 create-bucket / put-object / get-object (bytes compared) / presigned GET,
#   SQS create-queue / send-message / receive-message (body compared), first with AWS CLI v2, then with boto3.
# Usage: bash ops.sh <case> <endpoint> <verify: ca|off>
# Appends one line per call to $OUT/results.tsv: case, tool, call, exit code, detail (first error line or result).
# Client settings: the files the emulator wrote (shared read-only in /emu/9297), with one change: S3 path-style
# addressing, because a bucket host name like <bucket>.aws would not resolve on a Compose network.
set -uo pipefail
CASE=$1 EP=$2 VERIFY=$3
OUT=${OUT:-evidence/local}
R="$OUT/results.tsv"
D=/emu/9297
cp "$D/config" /tmp/config 2>/dev/null || : > /tmp/config
export AWS_CONFIG_FILE=/tmp/config AWS_SHARED_CREDENTIALS_FILE=$D/emulator_credentials
export AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1
export AWS_ENDPOINT_URL=$EP AWS_PAGER=""
[ -n "$(aws configure get default.s3.addressing_style 2>/dev/null)" ] || aws configure set default.s3.addressing_style path
CLIV=(); CURLV=(--cacert "$D/ca.pem")
if [ "$VERIFY" = ca ]; then export AWS_CA_BUNDLE=$D/ca.pem; else unset AWS_CA_BUNDLE; CLIV=(--no-verify-ssl); CURLV=(-k); fi
row() { printf '%s\t%s\t%s\t%s\t%s\n' "$CASE" "$1" "$2" "$3" "$(echo "$4" | tr '\t\n' '  ' | cut -c1-260)" >> "$R"; }
last() { grep -v -e '^\s*$' -e 'InsecureRequestWarning' -e 'warnings.warn' -e 'urllib3/connectionpool' | tail -1; }

echo "== case $CASE: endpoint $EP, TLS verify: $VERIFY, container $(cat /etc/hostname), python $(python3 -c 'import boto3,botocore;print("boto3",boto3.__version__,"botocore",botocore.__version__)' 2>&1)"
echo "   $(aws --version 2>&1)"
echo "   name lookup of the endpoint host: $(getent hosts "$(echo "$EP" | sed -E 's#^[a-z]+://([^:/]+).*#\1#')" | head -1 || echo none)"

out=$(curl -sS --max-time 10 "${CURLV[@]}" "$EP/__admin/health" 2>&1); rc=$?
row curl health "$rc" "$(echo "$out" | head -c 200)"

c=$(echo "$CASE" | tr "A-Z" "a-z"); B="b-$c-cli"; echo "hello from case $CASE" > /tmp/hello.txt
out=$(aws "${CLIV[@]}" s3api create-bucket --bucket "$B" 2>&1); rc=$?; row cli s3.create-bucket "$rc" "$(echo "$out" | last)"
out=$(aws "${CLIV[@]}" s3api put-object --bucket "$B" --key hello.txt --body /tmp/hello.txt --query ETag --output text 2>&1); rc=$?; row cli s3.put-object "$rc" "$(echo "$out" | last)"
out=$(aws "${CLIV[@]}" s3api get-object --bucket "$B" --key hello.txt /tmp/got.txt --query ContentLength --output text 2>&1); rc=$?
if [ $rc = 0 ]; then cmp -s /tmp/hello.txt /tmp/got.txt && out="bytes match" || { out="bytes differ"; rc=99; }; fi
row cli s3.get-object "$rc" "$(echo "$out" | last)"
url=$(aws "${CLIV[@]}" s3 presign "s3://$B/hello.txt" --expires-in 300 2>/dev/null | last)
out=$(curl -sS --max-time 10 "${CURLV[@]}" "$url" 2>&1); rc=$?
[ $rc = 0 ] && { [ "$out" = "$(cat /tmp/hello.txt)" ] && out="presigned GET bytes match (host $(echo "$url" | sed -E 's#^[a-z]+://([^/]+).*#\1#'))" || { out="presigned GET returned: $(echo "$out" | head -c 160)"; rc=99; }; }
row curl s3.presigned-get "$rc" "$out"
Q=$(aws "${CLIV[@]}" sqs create-queue --queue-name "q-$c-cli" --query QueueUrl --output text 2>&1); rc=$?; row cli sqs.create-queue "$rc" "$(echo "$Q" | last)"
Q=$(echo "$Q" | last)
out=$(aws "${CLIV[@]}" sqs send-message --queue-url "$Q" --message-body "msg-$CASE" --query MessageId --output text 2>&1); rc=$?; row cli sqs.send-message "$rc" "$(echo "$out" | last)"
out=$(aws "${CLIV[@]}" sqs receive-message --queue-url "$Q" --wait-time-seconds 2 --query 'Messages[0].Body' --output text 2>&1); rc=$?
[ $rc = 0 ] && { [ "$(echo "$out" | last)" = "msg-$CASE" ] && out="body matches" || { out="body: $(echo "$out" | last)"; rc=99; }; }
row cli sqs.receive-message "$rc" "$out"

python3 /lab/ops_boto3.py "$CASE" "$EP" "$VERIFY" >> "$R" 2>>"$OUT/boto3-stderr.log"
echo "   results:"; grep -P "^$CASE\t" "$R" | sed 's/^/     /'
