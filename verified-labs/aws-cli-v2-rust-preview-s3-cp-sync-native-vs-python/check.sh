#!/usr/bin/env bash
# One command, on your laptop: in a throwaway Amazon Linux 2023 container, install AWS Emulator and the AWS CLI v2
# Rust developer-preview build (Linux x86-64, from aws/aws-cli issue 10912), start the emulator, run run.sh (the same
# `aws s3` commands with AWS_CLI_NATIVE_ROUTER=python and =native), delete the container. Needs Docker.
# No AWS account and no cloud cost: every S3 call goes to the emulator on 127.0.0.1 inside the container.
# The preview build is a GitHub Actions artifact, so downloading it needs a GitHub login:
#   - either download it in your browser from the issue's "Linux x86-64" link and run PREVIEW_ZIP=/path/to/file.zip bash check.sh
#   - or set GH_TOKEN (any GitHub token; the artifact is on a public repository) and let the container fetch it.
# The preview binaries are unsigned and AWS says not to use them in production; this lab only runs them in the container.
# Built from labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/check.sh (same container and emulator start).
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "missing: docker"; exit 1; }
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
ZIPMOUNT=()
if [ -n "${PREVIEW_ZIP:-}" ]; then ZIPMOUNT=(-v "$(cd "$(dirname "$PREVIEW_ZIP")" && pwd)/$(basename "$PREVIEW_ZIP"):/preview.zip:ro"); fi
docker run --rm -v "$PWD:/lab" -w /lab "${ZIPMOUNT[@]}" -e OUT="$OUT" -e GH_TOKEN="${GH_TOKEN:-}" \
  -e SMALL_N="${SMALL_N:-}" -e LARGE_N="${LARGE_N:-}" -e REPS="${REPS:-}" \
  -e GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" -e RUNNER_NAME="${RUNNER_NAME:-}" amazonlinux:2023 bash -c '
  set -e
  PKG=https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest
  for i in 1 2 3; do dnf install -y -q python3 procps-ng util-linux unzip tar gzip findutils diffutils >/dev/null && break; sleep 5; done
  for i in 1 2 3; do dnf install -y -q "$PKG/aws-emulator-x86_64.rpm" >/dev/null && break; sleep 5; done
  case "$OUT" in /*) ;; *) OUT=/lab/$OUT;; esac   # absolute, because the unpack step below changes directory
  mkdir -p "$OUT"
  # The preview build: Linux x86-64 artifact 14364507362 of aws/aws-cli run 44151768125, the link in issue 10912
  ART=14364507362
  if [ -f /preview.zip ]; then cp /preview.zip /tmp/preview.zip; echo "preview zip: given with PREVIEW_ZIP" > "$OUT/preview.log"
  else
    [ -n "$GH_TOKEN" ] || { echo "cannot run here: set GH_TOKEN or PREVIEW_ZIP (see the top of check.sh)"; exit 1; }
    curl -s --max-time 30 -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/aws/aws-cli/actions/artifacts/$ART" > /tmp/art.json || true
    python3 - > "$OUT/preview.log" <<PY
import json
a = json.load(open("/tmp/art.json"))
print("artifact:", a.get("id"), a.get("name"), a.get("size_in_bytes"), "bytes")
print("created:", a.get("created_at"), "| expires:", a.get("expires_at"), "| expired:", a.get("expired"))
w = a.get("workflow_run") or {}
print("from aws/aws-cli run:", w.get("id"), "| branch:", w.get("head_branch"), "| commit:", w.get("head_sha"))
if "message" in a: print("API message:", a["message"])
PY
    curl -sfL --max-time 300 --retry 3 -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" \
      -o /tmp/preview.zip "https://api.github.com/repos/aws/aws-cli/actions/artifacts/$ART/zip" \
      || { echo "download of artifact $ART failed" | tee -a "$OUT/preview.log"; cat "$OUT/preview.log"; exit 1; }
  fi
  unset GH_TOKEN   # the token is only for the download; the preview binary never sees it
  echo "sha256: $(sha256sum /tmp/preview.zip | cut -d" " -f1)" >> "$OUT/preview.log"
  # Unpack whatever the artifact holds (a zip, maybe with an installer zip or tarball inside), then install it
  mkdir -p /tmp/p && cd /tmp/p && unzip -q -o /tmp/preview.zip
  for z in $(find . -maxdepth 3 -name "*.zip"); do unzip -q -o "$z" -d "${z%.zip}.d"; done
  for t in $(find . -maxdepth 3 \( -name "*.tar.gz" -o -name "*.tgz" \)); do mkdir -p "$t.d"; tar -xzf "$t" -C "$t.d"; done
  { echo "artifact contents (first 40 files):"; find . -maxdepth 6 -type f | head -40; } >> "$OUT/preview.log"
  INST=$(find . -maxdepth 6 -type f -name install -path "*aws/install" | head -1)
  if [ -n "$INST" ]; then bash "$INST" -i /opt/aws-preview -b /opt/aws-preview/bin >> "$OUT/preview.log" 2>&1; AWSBIN=/opt/aws-preview/bin/aws
  else AWSBIN=$(find /tmp/p -type f -name aws | head -1); chmod +x "$AWSBIN" 2>/dev/null || true; fi
  echo "aws binary: $AWSBIN" >> "$OUT/preview.log"
  cd /lab
  cat "$OUT/preview.log"
  [ -n "$AWSBIN" ] && [ -x "$AWSBIN" ] || { echo "no aws binary found in the artifact"; exit 1; }
  aws-emulator > /tmp/emulator.log 2>&1 &
  for i in $(seq 1 60); do [ -f ~/.aws/emulator/9297/ca.pem ] && curl -s --max-time 5 --cacert ~/.aws/emulator/9297/ca.pem https://127.0.0.1:9297/__admin/health >/dev/null && break; sleep 1; done
  # The client settings the emulator docs give (the same ones the emulator labs use)
  export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
  export AWS_CONFIG_FILE=~/.aws/emulator/9297/config AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
  export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
  AWSBIN="$AWSBIN" bash run.sh
  # the emulator logs a TLS warning per connection; keep the first 200 lines and a count of the rest
  { head -200 /tmp/emulator.log; echo "... $(wc -l < /tmp/emulator.log) lines in total"; } > "$OUT/emulator.log" || true'
