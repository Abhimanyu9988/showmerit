#!/usr/bin/env bash
# "Request has expired": a presigned S3 link, made on purpose for 60 seconds, is opened again after that.
# The link lives on Versity S3 Gateway, an open-source S3-compatible server on this machine, so no AWS account is needed. Real Amazon S3 is asked
# once with an expired link signed with the example key from AWS's own docs, only to compare the error text.
# A small free model on the same machine (Ollama, gemma4:e2b) gets the error and the link, then our Python line.
# TEST 1 = its first command, run as given. TEST 2 = its new line, run as given; the new link must still open after 70 seconds.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
MODEL=gemma4:e2b
. /etc/os-release; echo "$PRETTY_NAME, $(python3 --version)"
pip install -q -U --break-system-packages boto3 2>/dev/null || pip install -q boto3; python3 -c "import boto3;print('boto3',boto3.__version__)"; aws --version
IMG=ghcr.io/versity/versitygw:v1.12.0
docker run -d --name gw -p 9000:7070 -e ROOT_ACCESS_KEY=labuser -e ROOT_SECRET_KEY=labsecret123 --entrypoint sh $IMG -c 'mkdir -p /tmp/gw && exec $(command -v versitygw || echo /usr/local/bin/versitygw) posix /tmp/gw' >/dev/null || { echo "LAB INCOMPLETE: S3 server"; exit 1; }
sleep 3; docker image inspect $IMG --format '{{index .RepoDigests 0}}'; docker logs gw 2>&1 | head -20
export AWS_ACCESS_KEY_ID=labuser AWS_SECRET_ACCESS_KEY=labsecret123 AWS_DEFAULT_REGION=us-east-1 AWS_ENDPOINT_URL=http://localhost:9000
if [ -e REPLAY ]; then python3 replay.py; exit; fi   # only TEST 2 on the saved answers; delete the file REPLAY to ask the model again
[ "$(df -BG --output=avail / | tail -1 | tr -dc 0-9)" -ge 20 ] || sudo rm -rf /usr/local/lib/android
curl -fsSL https://ollama.com/install.sh | sh >/dev/null 2>&1; ollama -v; ollama pull $MODEL >/dev/null 2>&1 || { echo "LAB INCOMPLETE: model"; exit 1; }
ollama list
export AWS_ACCESS_KEY_ID=labuser AWS_SECRET_ACCESS_KEY=labsecret123 AWS_DEFAULT_REGION=us-east-1 AWS_ENDPOINT_URL=http://localhost:9000
python3 lab.py "$OUT" $MODEL
