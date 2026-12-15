#!/usr/bin/env bash
# One command, on your laptop: install AWS Emulator and Terraform in a throwaway Amazon Linux 2023 container, start
# the emulator, run run.sh (one aws_s3_bucket with hashicorp/aws 6.22.0, 6.23.0 and the newest 6.x), delete the
# container. Needs Docker. No AWS account, no cloud cost; only the emulator, Terraform and the provider are downloaded.
# Built from labs/aws-emulator-vs-real-aws-same-script/check.sh (same container and emulator start).
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
docker run --rm -v "$PWD:/lab" -w /lab -e OUT="$OUT" -e TF_VERSION="${TF_VERSION:-}" -e AWS_LATEST="${AWS_LATEST:-}" -e GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" -e RUNNER_NAME="${RUNNER_NAME:-}" amazonlinux:2023 bash -c '
  set -e
  PKG=https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest
  for i in 1 2 3; do dnf install -y -q awscli-2 python3 procps-ng util-linux unzip >/dev/null && break; sleep 5; done
  for i in 1 2 3; do dnf install -y -q "$PKG/aws-emulator-x86_64.rpm" >/dev/null && break; sleep 5; done
  # Terraform: the version you set in TF_VERSION, else the newest release from HashiCorp checkpoint
  V=${TF_VERSION:-$(curl -s --max-time 30 --retry 3 https://checkpoint-api.hashicorp.com/v1/check/terraform | python3 -c "import json,sys; print(json.load(sys.stdin)[\"current_version\"])")}
  curl -sfL --max-time 120 --retry 3 -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/${V}/terraform_${V}_linux_amd64.zip"
  unzip -q -o /tmp/tf.zip -d /usr/local/bin terraform
  aws-emulator > /tmp/emulator.log 2>&1 &
  for i in $(seq 1 60); do [ -f ~/.aws/emulator/9297/ca.pem ] && curl -s --max-time 5 --cacert ~/.aws/emulator/9297/ca.pem https://127.0.0.1:9297/__admin/health >/dev/null && break; sleep 1; done
  # The client settings the emulator docs give (the same ones issue aws/aws-emulator#56 used)
  export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
  export AWS_CONFIG_FILE=~/.aws/emulator/9297/config AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
  export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
  bash run.sh
  cp /tmp/emulator.log "$OUT/emulator.log" || true'
# The article's result: apply works with provider 6.22.0 and fails with 6.23.0. Anything else fails this check.
got=$(awk -F'\t' '$2=="6.22.0" || $2=="6.23.0" {printf "%s:%s ", $2, $4}' "$OUT/results.tsv")
[ "$got" = "6.22.0:0 6.23.0:1 " ] || { echo "CHECK FAILED: apply exit codes: expected 6.22.0:0 6.23.0:1, got: $got"; exit 1; }
