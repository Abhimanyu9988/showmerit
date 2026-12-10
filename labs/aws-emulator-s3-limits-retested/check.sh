#!/usr/bin/env bash
# One command, on your laptop: in a throwaway Amazon Linux 2023 container, install AWS CLI v2 and the newest AWS
# Emulator, start the emulator, run run.sh (the size and count cases from aws/aws-emulator issues 67, 30, 73 and 74,
# with the reporters' own sizes, then past them), delete the container. Needs Docker.
# No AWS account and no cloud cost: every call goes to the emulator on 127.0.0.1 inside the container.
# Built from labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/check.sh without the preview build (same
# container and emulator start), with awscli-2 from the Amazon Linux repository as in
# labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/check.sh.
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
docker run --rm -v "$PWD:/lab" -w /lab -e OUT="$OUT" \
  -e GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" -e RUNNER_NAME="${RUNNER_NAME:-}" amazonlinux:2023 bash -c '
  set -e
  PKG=https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest
  for i in 1 2 3; do dnf install -y -q awscli-2 python3 procps-ng util-linux findutils >/dev/null && break; sleep 5; done
  for i in 1 2 3; do dnf install -y -q "$PKG/aws-emulator-x86_64.rpm" >/dev/null && break; sleep 5; done
  case "$OUT" in /*) ;; *) OUT=/lab/$OUT;; esac
  mkdir -p "$OUT"
  aws-emulator --help > "$OUT/emulator-help.txt" 2>&1 || true
  { echo "files the RPM installs:"; rpm -ql aws-emulator | grep -v "^/usr/lib/.build-id" | head -40; } > "$OUT/emulator-files.txt" 2>&1 || true
  aws-emulator > /tmp/emulator.log 2>&1 &
  for i in $(seq 1 60); do [ -f ~/.aws/emulator/9297/ca.pem ] && curl -s --max-time 5 --cacert ~/.aws/emulator/9297/ca.pem https://127.0.0.1:9297/__admin/health >/dev/null && break; sleep 1; done
  # The client settings the emulator docs give (the same ones the other emulator labs use)
  export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
  export AWS_CONFIG_FILE=~/.aws/emulator/9297/config AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
  export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
  bash run.sh
  # the emulator logs a TLS warning per connection; keep the first 200 lines, any line naming a limit, and a count
  { head -200 /tmp/emulator.log; echo "--- lines naming a limit or refusal:"; grep -v "Illegal SNI" /tmp/emulator.log | grep -i -E "limit|at most|keeps|past the|too large|status.?413" | head -50; echo "... $(wc -l < /tmp/emulator.log) lines in total"; } > "$OUT/emulator.log" || true'
