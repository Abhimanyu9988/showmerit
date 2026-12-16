#!/usr/bin/env bash
# One command, on your laptop: AWS Emulator as its own Docker Compose service (`aws`), and a separate test container
# that calls it the ways people try (aws/aws-emulator#23): by service name with the emulator's CA trusted, from inside
# the emulator's network namespace, through a socat TLS-to-HTTP front, and with TLS verification off (not recommended).
# Every case runs the same S3 and SQS calls with AWS CLI v2 and boto3 (ops.sh, ops_boto3.py). Needs Docker with
# Compose v2. No AWS account and no cloud cost. Results: $OUT/results.tsv and $OUT/run.log.
# Built from labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/check.sh (same Amazon Linux 2023 base and
# emulator RPM); the new part is the second container on a Compose network.
set -uo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "missing: docker compose v2"; exit 1; }
OUT=${OUT:-evidence/local}
rm -rf "$OUT"; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
export OUT
DC=(docker compose -p emu-lab)
trap '"${DC[@]}" down -v --remove-orphans >/dev/null 2>&1' EXIT
printf 'case\ttool\tcall\texit\tdetail\n' > "$OUT/results.tsv"

echo "== build (Amazon Linux 2023: emulator image with the AWS Emulator RPM; client image with AWS CLI v2 and boto3)"
"${DC[@]}" --profile client build -q || { echo "build failed"; exit 1; }
"${DC[@]}" up -d --wait aws || { echo "emulator did not become healthy"; "${DC[@]}" logs aws | tail -50; exit 1; }
E() { "${DC[@]}" exec -T aws "$@"; }
san() { E sh -c 'openssl x509 -in /root/.aws/emulator/9297/ca.pem -noout -ext subjectAltName 2>&1; echo "-- served certificate:"; echo | openssl s_client -connect 127.0.0.1:9297 -servername localhost 2>/dev/null | openssl x509 -noout -subject -issuer -fingerprint -sha256 -ext subjectAltName 2>&1'; }

echo "== emulator facts"
echo "   GitHub run: ${GITHUB_RUN_ID:-local} | runner: ${RUNNER_NAME:-local} | started $(date -u +%FT%TZ)"
E aws-emulator -v 2>&1 | sed 's/^/   /'
echo "-- aws-emulator --help"; E aws-emulator --help 2>&1 | tee "$OUT/emulator-help.txt" | sed 's/^/   /'
for sub in $(E aws-emulator --help 2>/dev/null | awk '/^Commands:/{f=1;next} f&&/^[[:space:]]+[a-z]/{print $1} f&&/^$/{f=0}' | grep -v '^help$'); do
  echo "-- aws-emulator $sub --help"; E aws-emulator "$sub" --help 2>&1 | tee -a "$OUT/emulator-help.txt" | sed 's/^/   /'
done
echo "-- files the RPM installs (docs, config)"; E sh -c 'rpm -ql aws-emulator | grep -v "^/usr/lib/.build-id" | head -40' | sed 's/^/   /'
echo "-- listening sockets in the emulator container"; E ss -ltnH | sed 's/^/   /'
echo "-- emulator folder (shared with clients through the emu volume)"; E ls -l /root/.aws/emulator /root/.aws/emulator/9297 | sed 's/^/   /'
echo "-- client config file the emulator wrote (/root/.aws/emulator/9297/config)"; E cat /root/.aws/emulator/9297/config | sed 's/^/   /'
echo "-- emulator config.toml (if any)"; E sh -c 'cat /root/.aws/emulator/config.toml 2>/dev/null | grep -v -i -e secret -e key || echo "   (none)"' | sed 's/^/   /'
echo "-- CA certificate: subject alternative names"; san | tee "$OUT/san-start1.txt" | sed 's/^/   /'
CA1=$(E sh -c 'sha256sum /root/.aws/emulator/9297/ca.pem' | cut -c1-16)

run_case() { # case service endpoint verify
  echo; echo "######## case $1: $2 -> $3 (verify: $4)"
  "${DC[@]}" run --rm --no-deps -T -e OUT="$OUT" "$2" bash ops.sh "$1" "$3" "$4" 2>&1 | grep -v -e '^ Container ' -e 'Creating\|Created\|Starting\|Started\|Waiting\|Healthy'
}
run_case A client    https://aws:9297       ca    # the layout people want: service name, emulator CA trusted (default bind)
run_case B client-ns https://127.0.0.1:9297 ca    # network_mode: service:aws, so 127.0.0.1 is the emulator
echo; echo "== socat front (the workaround in #23): http://aws:4566 -> https://127.0.0.1:9297 inside the emulator container"
"${DC[@]}" exec -d -T aws socat TCP-LISTEN:4566,fork,reuseaddr OPENSSL:127.0.0.1:9297,verify=0
sleep 2; E ss -ltnH | sed 's/^/   /'
run_case C client    http://aws:4566        ca

echo; echo "== restart the emulator container (same volume): does the CA certificate change?"
"${DC[@]}" restart aws >/dev/null 2>&1; "${DC[@]}" up -d --wait aws >/dev/null 2>&1
san > "$OUT/san-restart.txt"
CA2=$(E sh -c 'sha256sum /root/.aws/emulator/9297/ca.pem' | cut -c1-16)
echo "   ca.pem sha256 before restart: $CA1 | after: $CA2 | $( [ "$CA1" = "$CA2" ] && echo same || echo changed )"
printf 'restart\t-\tca.pem-sha256\t%s\t%s -> %s\n' "$( [ "$CA1" = "$CA2" ] && echo 0 || echo 1 )" "$CA1" "$CA2" >> "$OUT/results.tsv"

echo; echo "== the emulator's own option: start it with --bind 0.0.0.0 (aws-emulator --help: default 127.0.0.1)"
export EMULATOR_CMD="aws-emulator --bind 0.0.0.0"   # exported so later compose calls keep this command
"${DC[@]}" up -d --wait --force-recreate aws >/dev/null 2>&1 || { echo "emulator with --bind 0.0.0.0 did not become healthy"; }
echo "-- command: $("${DC[@]}" exec -T aws sh -c 'tr "\0" " " < /proc/1/cmdline')"
echo "-- listening sockets"; E ss -ltnH | sed 's/^/   /'
echo "-- client config file the emulator wrote"; E cat /root/.aws/emulator/9297/config | sed 's/^/   /'
echo "-- CA certificate: subject alternative names"; san | tee "$OUT/san-bind.txt" | sed 's/^/   /'
run_case D client    https://aws:9297       ca    # --bind 0.0.0.0, service name, emulator CA trusted
run_case E client    https://aws:9297       off   # --bind 0.0.0.0, TLS verification off: not recommended

echo; echo "== results"; column -t -s $'\t' "$OUT/results.tsv" | cut -c1-200
{ "${DC[@]}" logs --no-color aws 2>/dev/null | grep -v 'Illegal SNI' | head -150; echo "... SNI warnings: $("${DC[@]}" logs --no-color aws 2>/dev/null | grep -c 'Illegal SNI')"; } > "$OUT/emulator.log"
echo "finished $(date -u +%FT%TZ)"
# The article's result: every call fails in cases A and D, and every call works in B, C and E. Anything else fails.
got=$(awk -F'\t' '$1 ~ /^[A-E]$/ {n[$1]++; ok[$1]+=($4==0)} END {for (i=1; i<=5; i++) {c=substr("ABCDE",i,1); printf "%s:%d/%d ", c, ok[c], n[c]}}' "$OUT/results.tsv")
[ "$got" = "A:0/15 B:15/15 C:15/15 D:0/15 E:15/15 " ] || { echo "CHECK FAILED: calls that worked: expected A:0/15 B:15/15 C:15/15 D:0/15 E:15/15, got: $got"; exit 1; }
