#!/usr/bin/env bash
# A Lambda that succeeds and answers null. Runs in AWS's own Lambda container image (nodejs:24) with its Runtime Interface
# Emulator, on this machine: no AWS account, no cost. A tiny price server on the same Docker network is what it calls.
# Every folder with an index.mjs is one version of the handler; each is invoked three times.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
IMG=public.ecr.aws/lambda/nodejs:24
docker pull -q $IMG; docker image inspect $IMG --format '{{index .RepoDigests 0}}'; docker run --rm --entrypoint node $IMG --version
docker network create lab >/dev/null
docker run -d --name prices --network lab -v "$PWD/prices:/srv:ro" -w /srv python:3.14-alpine python -m http.server 8000 >/dev/null; sleep 3
for d in */; do d=${d%/}; [ -f $d/index.mjs ] || continue
  echo; echo "######## $d"; cat $d/index.mjs
  echo "--- TEST 1, ChatGPT: does the handler return it?  grep -n \"^[^/]*return\" $d/index.mjs   (skips our comment lines)"; grep -n "^[^/]*return" $d/index.mjs || echo "(no match, exit 1)"
  docker run -d --name fn-$d --network lab -p 9000:8080 -v "$PWD/$d:/var/task:ro" $IMG index.handler >/dev/null; sleep 3
  for i in 1 2 3; do echo "invoke $i: $(curl -s -m 20 -w '  [HTTP %{http_code}]' localhost:9000/2015-03-31/functions/function/invocations -d '{}')"; done
  sleep 2; echo "--- function log"; docker logs fn-$d 2>&1; docker rm -f fn-$d >/dev/null
done
