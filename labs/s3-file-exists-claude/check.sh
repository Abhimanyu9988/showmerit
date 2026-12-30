#!/usr/bin/env bash
# Error. Prompt. Proof. #5 (30 Dec 2026): "The File Exists. S3 Says It Doesn't." (NoSuchKey)
# Real Amazon S3, $0: NOAA's public open-data bucket noaa-ghcn-pds, read without credentials (--no-sign-request / UNSIGNED).
# Our script builds the key with urlparse("s3://noaa-ghcn-pds/ghcnd-countries.txt").path, which keeps the leading slash.
# Pass test, written before asking the AI: the script prints the file's first line, "AC Antigua and Barbuda", exit 0.
# It runs Claude's commands from two incognito chats (claude-chat1.md, claude-chat2.md) in order:
#   START   aws s3 ls shows the file; the script fails with NoSuchKey
#   TEST 1  Claude's first command (both chats: botocore request logging, chat 1 greps GetObject, chat 2 'Making request')
#           -> which url the script really asks for
#   TEST 2  Claude's fix  Key=key.lstrip("/")  -> the script prints the first line
#   also    Claude's literal call  get_object(Bucket="noaa-ghcn-pds", Key="ghcnd-countries.txt")  and the key with the slash, directly
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
V=$(mktemp -d); python3 -m venv "$V" && "$V/bin/pip" install -q boto3==1.45.10 > /dev/null 2>&1
PY=$V/bin/python
W=$(mktemp -d); cp "$HERE"/fetch_countries*.py "$W"/; cd "$W"
{ python3 --version; "$PY" --version; "$PY" -c "import boto3, botocore; print('boto3', boto3.__version__, 'botocore', botocore.__version__)"; aws --version; } > "$OUT/versions.txt" 2>&1
F=$OUT/film.txt
{
echo "== START: aws s3 ls s3://noaa-ghcn-pds/ghcnd-countries.txt --no-sign-request"
aws s3 ls s3://noaa-ghcn-pds/ghcnd-countries.txt --no-sign-request 2>&1
echo "== START: python fetch_countries.py"
"$PY" fetch_countries.py 2>&1 | tail -1; echo "exit ${PIPESTATUS[0]}"
echo "== TEST 1 (chat 1): botocore request logging | grep GetObject  (url only)"
"$PY" -c "import boto3, runpy; boto3.set_stream_logger('botocore.endpoint'); runpy.run_path('fetch_countries.py', run_name='__main__')" 2>&1 | grep GetObject | grep -o "'url': '[^']*'"
echo "== TEST 1 (chat 2): botocore request logging | grep 'Making request'  (url only)"
"$PY" -c "import boto3, runpy; boto3.set_stream_logger('botocore.endpoint'); runpy.run_path('fetch_countries.py', run_name='__main__')" 2>&1 | grep 'Making request' | grep -o "'url': '[^']*'"
echo "== the key the script sends"
"$PY" -c "from urllib.parse import urlparse; print(repr(urlparse('s3://noaa-ghcn-pds/ghcnd-countries.txt').path))"
echo "== TEST 2: the fix, Key=key.lstrip(\"/\"): python fetch_countries_fixed.py"
"$PY" fetch_countries_fixed.py 2>&1 | tail -1; echo "exit ${PIPESTATUS[0]}"
echo "== Claude's literal call: get_object(Bucket=\"noaa-ghcn-pds\", Key=\"ghcnd-countries.txt\")"
"$PY" -c "
import boto3; from botocore import UNSIGNED; from botocore.config import Config
s3=boto3.client('s3', region_name='us-east-1', config=Config(signature_version=UNSIGNED))
print(s3.get_object(Bucket='noaa-ghcn-pds', Key='ghcnd-countries.txt')['Body'].read().decode().splitlines()[0])" 2>&1 | tail -1
echo "== the key with the slash, asked for directly: aws s3api head-object --key /ghcnd-countries.txt"
aws s3api head-object --bucket noaa-ghcn-pds --key /ghcnd-countries.txt --no-sign-request 2>&1 | tail -1
} > "$F" 2>&1
cd "$HERE"; rm -rf "$V" "$W"
cp "$HERE"/claude-chat*.md "$OUT"/ 2>/dev/null
ls=$(grep -c ' 3659 ghcnd-countries.txt$' "$F"); nsk=$(grep -c '^botocore.errorfactory.NoSuchKey: An error occurred (NoSuchKey) when calling the GetObject operation: The specified key does not exist.$' "$F")
url=$(grep -c "'url': 'https://noaa-ghcn-pds.s3.amazonaws.com//ghcnd-countries.txt'" "$F"); ok=$(grep -c '^AC Antigua and Barbuda *$' "$F")
nf=$(grep -c 'Not Found' "$F")
{ echo "ls shows the file (3659 bytes): $ls (want 1)"; echo "NoSuchKey from the script: $nsk (want 1)"
  echo "url with // in test 1: $url (want 2: chat 1 and chat 2 commands)"; echo "first line printed: $ok (want 2: the fix and the literal call)"
  echo "head-object on /ghcnd-countries.txt Not Found: $nf (want 1)"
  [ "$ls" = 1 ] && [ "$nsk" = 1 ] && [ "$url" = 2 ] && [ "$ok" = 2 ] && [ "$nf" = 1 ] && echo "VERDICT: PASS" || echo "VERDICT: FAIL"; } > "$OUT/verdict.txt"
date -u +"end %F %T UTC" >> "$OUT/when.txt"; cat "$OUT/verdict.txt"
