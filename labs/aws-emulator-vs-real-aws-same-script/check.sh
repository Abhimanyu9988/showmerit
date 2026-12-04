#!/usr/bin/env bash
# One command, on your laptop: install AWS Emulator in a throwaway Amazon Linux 2023 container, start it, run run.sh
# against it, delete the container. Needs Docker. No AWS account, nothing leaves the container.
# For the real-AWS side: TARGET=aws bash run.sh (uses your AWS credentials, creates and deletes a few resources).
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/emulator}
mkdir -p "$OUT"
docker run --rm -v "$PWD:/lab" -w /lab -e OUT="$OUT" amazonlinux:2023 bash -c '
  set -e
  PKG=https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest
  dnf install -y -q awscli-2 python3 procps-ng util-linux >/dev/null
  dnf install -y -q "$PKG/aws-emulator-x86_64.rpm" >/dev/null
  aws-emulator > /tmp/emulator.log 2>&1 &
  for i in $(seq 1 60); do [ -f ~/.aws/emulator/9297/ca.pem ] && curl -s --cacert ~/.aws/emulator/9297/ca.pem https://127.0.0.1:9297/__admin/health >/dev/null && break; sleep 1; done
  export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
  export AWS_CONFIG_FILE=~/.aws/emulator/9297/config AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
  export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem CURL_CA=~/.aws/emulator/9297/ca.pem IAM_WAIT=1
  TARGET=emulator bash run.sh
  cp /tmp/emulator.log "$OUT/emulator.log" || true'
