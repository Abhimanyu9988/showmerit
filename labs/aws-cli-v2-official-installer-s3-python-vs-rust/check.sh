#!/usr/bin/env bash
# One command, on your laptop: in a throwaway Amazon Linux 2023 container, install AWS Emulator and three AWS CLI v2
# builds (official 2.39.7, the newest official one, the Rust developer preview), run run.sh, delete the container.
# No AWS account and no cloud cost: every S3 call goes to the emulator on 127.0.0.1 inside the container.
# The preview is a GitHub Actions artifact, so it needs GH_TOKEN (any GitHub token); without it that column is skipped.
# Built from labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/check.sh (same container, emulator and preview).
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
docker run --rm -v "$PWD:/lab" -w /lab -e OUT="$OUT" -e GH_TOKEN="${GH_TOKEN:-}" -e PINNED="${PINNED:-2.39.7}" \
  -e SMALL_N="${SMALL_N:-}" -e LARGE_N="${LARGE_N:-}" -e REPS="${REPS:-}" \
  -e GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" -e RUNNER_NAME="${RUNNER_NAME:-}" amazonlinux:2023 bash -c '
  set -e
  case "$OUT" in /*) ;; *) OUT=/lab/$OUT;; esac
  mkdir -p "$OUT"; : > "$OUT/install.log"
  for i in 1 2 3; do dnf install -y -q python3 procps-ng util-linux unzip tar gzip findutils diffutils >/dev/null && break; sleep 5; done
  PKG=https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest
  for i in 1 2 3; do dnf install -y -q "$PKG/aws-emulator-x86_64.rpm" >/dev/null && break; sleep 5; done

  # The two official builds, from the address in the AWS CLI install guide
  official() {   # official <name> <zip file name>
    curl -sfL --max-time 300 --retry 3 -D "/tmp/$1.headers" -o "/tmp/$1.zip" "https://awscli.amazonaws.com/$2" || { echo "download failed: $2"; exit 1; }
    mkdir -p "/tmp/$1" && unzip -q -o "/tmp/$1.zip" -d "/tmp/$1"
    bash "/tmp/$1/aws/install" -i "/opt/$1" -b "/opt/$1/bin" >/dev/null
    { echo "[$1] https://awscli.amazonaws.com/$2"
      echo "[$1] $(grep -i "^last-modified" "/tmp/$1.headers" | tr -d "\r")"
      echo "[$1] sha256 $(sha256sum "/tmp/$1.zip" | cut -d" " -f1)"; } >> "$OUT/install.log"
  }
  official pinned "awscli-exe-linux-x86_64-$PINNED.zip"
  official latest "awscli-exe-linux-x86_64.zip"
  CLIS="pinned=/opt/pinned/bin/aws latest=/opt/latest/bin/aws"

  # The Rust developer preview: Linux x86-64 artifact 14364507362 of aws/aws-cli run 44151768125, the link in issue 10912
  if [ -n "$GH_TOKEN" ] && curl -sfL --max-time 300 --retry 3 -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" \
      -o /tmp/preview.zip "https://api.github.com/repos/aws/aws-cli/actions/artifacts/14364507362/zip"; then
    mkdir -p /opt/preview && unzip -q -o /tmp/preview.zip -d /opt/preview
    for z in $(find /opt/preview -maxdepth 3 -name "*.zip"); do unzip -q -o "$z" -d "${z%.zip}.d"; done
    for t in $(find /opt/preview -maxdepth 3 \( -name "*.tar.gz" -o -name "*.tgz" \)); do mkdir -p "$t.d"; tar -xzf "$t" -C "$t.d"; done
    P=$(find /opt/preview -type f -name aws | head -1)
    [ -n "$P" ] && { chmod +x "$P"; CLIS="$CLIS preview=$P"; }
    echo "[preview] artifact 14364507362, sha256 $(sha256sum /tmp/preview.zip | cut -d" " -f1), binary $P" >> "$OUT/install.log"
  else echo "[preview] skipped: no GH_TOKEN, or the artifact is gone" >> "$OUT/install.log"; fi
  unset GH_TOKEN   # only for that download; no AWS CLI build ever sees it
  cat "$OUT/install.log"

  cd /lab
  aws-emulator > /tmp/emulator.log 2>&1 &
  for i in $(seq 1 60); do [ -f ~/.aws/emulator/9297/ca.pem ] && curl -s --max-time 5 --cacert ~/.aws/emulator/9297/ca.pem https://127.0.0.1:9297/__admin/health >/dev/null && break; sleep 1; done
  export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
  export AWS_CONFIG_FILE=~/.aws/emulator/9297/config AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
  export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
  OUT="$OUT" CLIS="$CLIS" bash run.sh
'
