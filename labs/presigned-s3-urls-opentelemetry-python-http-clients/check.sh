#!/usr/bin/env bash
# Which OpenTelemetry Python HTTP clients still write a presigned S3 URL's signature into a trace, and does one Collector
# rule take it out? No AWS, no Splunk, no key: boto3 signs with AWS's example key and a small server plays S3. Needs Docker.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
COL=otel/opentelemetry-collector-contrib:0.167.0
D=$(mktemp -d); chmod 777 "$D"
pull() { for t in 1 2 3 4; do docker pull -q "$1" && return; sleep $((t*10)); done; return 1; }
clean() { docker rm -f otelcol target >/dev/null 2>&1 || true; docker network rm presign >/dev/null 2>&1 || true; }
trap clean EXIT; clean
date -u +"start %FT%TZ"
pull $COL; pull python:3.13-slim
for i in $COL python:3.13-slim; do docker image inspect -f "$i {{index .RepoDigests 0}}" $i; done | tee "$OUT/images.txt"
docker network create presign >/dev/null
docker run -d --name target --network presign -v "$PWD/target.py:/t.py:ro" python:3.13-slim python /t.py >/dev/null
docker run -d --name otelcol --user 0 --network presign -v "$PWD/collector.yaml:/c.yaml:ro" -v "$D:/data" $COL --config /c.yaml >/dev/null
sleep 5; docker ps --format '{{.Names}} {{.Status}}'
for v in "0.66b2 1.45.2" "0.66b3 1.45.3" "0.67b2 1.46.2"; do set -- $v
  docker build -q --build-arg CONTRIB=$1 --build-arg SDK=$2 -t presign:$1 .
  docker run --rm --network presign presign:$1 bash drive.sh $1
done
sleep 3; docker stop otelcol >/dev/null; docker logs otelcol 2>&1 | tail -20
docker run --rm -v "$PWD/analyze.py:/a.py:ro" -v "$D:/data:ro" -v "$OUT:/out" python:3.13-slim python /a.py /data /out
column -t -s $'\t' "$OUT/results.tsv"
date -u +"end %FT%TZ"; sha256sum "$OUT/results.tsv"
