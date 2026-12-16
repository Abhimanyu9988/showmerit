#!/usr/bin/env bash
# Lab: labs/reply-2026-12-16-emulator-s3control, adapted from labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23.
# Runs inside the container check.sh starts, with AWS Emulator up on 127.0.0.1:9297 and the documented client settings
# exported. One Terraform config, one aws_s3_bucket and nothing else; the only thing that changes per case is the
# hashicorp/aws provider version (and, in case 4, one test-only workaround). Each case records init, apply, whether
# the bucket exists afterwards, a second plan, and destroy. Results go to $OUT/results.tsv.
set -uo pipefail
OUT=${OUT:-evidence/local}
mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
export TF_IN_AUTOMATION=1 TF_INPUT=0 CHECKPOINT_DISABLE=1 TF_PLUGIN_CACHE_DIR=/tmp/tf-plugins
mkdir -p "$TF_PLUGIN_CACHE_DIR"
LATEST=${AWS_LATEST:-$(curl -s --max-time 30 --retry 3 https://registry.terraform.io/v1/providers/hashicorp/aws/versions | python3 -c '
import json, sys
vs = [v["version"] for v in json.load(sys.stdin)["versions"]]
six = [v for v in vs if v.startswith("6.") and v.replace(".", "").isdigit()]
print(max(six, key=lambda v: tuple(int(p) for p in v.split("."))))')}
SUF=$(head -c3 /dev/urandom | od -An -tx1 | tr -d ' \n')

echo "== versions"
echo "   $(aws-emulator -v 2>&1 | head -1) | $(terraform version | head -1) | newest hashicorp/aws 6.x: $LATEST"
echo "   $(aws --version 2>&1)"
echo "   account: $(aws sts get-caller-identity --query Account --output text 2>&1)"
echo "   client settings exported by check.sh:"
for v in AWS_ENDPOINT_URL AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE AWS_CA_BUNDLE AWS_DISABLE_HOST_PREFIX_INJECTION AWS_REGION AWS_EC2_METADATA_DISABLED; do echo "     $v=${!v:-<not set>}"; done
echo "   GitHub run: ${GITHUB_RUN_ID:-local} | runner: ${RUNNER_NAME:-local}"
echo "   started $(date -u +%FT%TZ)"
printf 'case\tprovider\tinit_exit\tapply_exit\tbucket_exists\tplan_again_exit\tdestroy_exit\tleft_over\terror\n' > "$OUT/results.tsv"

# first line of the first Terraform error, without colour codes
err() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -m1 -A3 '^│ Error\|^Error' | tr -s ' \n│' ' ' | cut -c1-300; }

# case <id> <provider version> <extra provider lines>
tcase() {
  local id=$1 ver=$2 extra=${3:-} d=/tmp/tf-case$1 b="tf-emu-$1-$SUF"
  rm -rf "$d"; mkdir -p "$d"
  cat > "$d/main.tf" <<TF
terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "= $ver" }
  }
}
provider "aws" {
  s3_use_path_style = true
$extra
}
resource "aws_s3_bucket" "b" {
  bucket = "$b"
}
TF
  echo; echo "== CASE $id: hashicorp/aws $ver, bucket $b"
  sed 's/^/   | /' "$d/main.tf"
  (cd "$d" && terraform init -no-color > init.log 2>&1); local ie=$?
  echo "   init exit $ie: $(grep -m1 -E 'Installed hashicorp/aws|Using hashicorp/aws|Error' "$d/init.log")"
  (cd "$d" && TF_LOG=DEBUG TF_LOG_PATH="$d/debug.log" timeout 300 terraform apply -auto-approve -no-color > apply.log 2>&1); local ae=$?
  echo "   apply exit $ae"; grep -E 'Creating|Creation complete|Still creating' "$d/apply.log" | head -4 | sed 's/^/   > /'
  local e; e=$(err "$d/apply.log"); [ -n "$e" ] && echo "   apply error: $e"
  # Every S3 Control call the provider made during apply, from its debug log: operation, URL and HTTP status
  python3 - "$d/debug.log" <<'PY'
import re, sys
calls = []
for line in open(sys.argv[1], errors="replace"):
    if "S3 Control" not in line or "HTTP Re" not in line:
        continue
    kind = "request " if "HTTP Request Sent" in line else "response" if "HTTP Response Received" in line else None
    if not kind:
        continue
    f = lambda k: (re.search(k + r'=("[^"]*"|\S+)', line) or [None, "-"])[1].strip('"')
    op = (re.search(r'(?:aws\.operation|rpc\.method)="?([A-Za-z]+)', line) or [None, "-"])[1]
    status = (re.search(r'status_code"?[=:]\s*"?(\d{3})', line) or [None, "-"])[1]
    url = (re.search(r'(?:http\.url|url\.full)"?[=:]\s*"?(https?://[^\s"]+)', line) or [None, "-"])[1]
    calls.append(f"{kind} {op} url={url} status={status}")
    if kind == "response" and status == "-":     # unknown field names: keep the raw line, credentials masked
        calls.append("raw " + re.sub(r"(?i)(authorization|credential|signature|token|secret)[^ ]*", "<redacted>", line.split(": ", 1)[-1].strip())[:400])
print(f"   S3 Control calls in apply's debug log: {sum(c.startswith('request') for c in calls)} requests, {sum(c.startswith('response') for c in calls)} responses")
for c in calls[:6]:
    print("   S3 Control " + c[:420])
if not calls:   # a log format this parser doesn't know: show the raw lines that name the call instead
    raw = [l for l in open(sys.argv[1], errors="replace") if "ListTagsForResource" in l]
    print(f"   lines naming ListTagsForResource in apply's debug log: {len(raw)}")
    for l in raw[:3]:
        print("   raw: " + re.sub(r"(?i)(authorization|credential|signature|token)\S*", "<redacted>", l.strip())[:250])
PY
  local ex=no; aws s3api head-bucket --bucket "$b" >/dev/null 2>&1 && ex=yes
  echo "   bucket exists after apply (aws s3api head-bucket): $ex"
  echo "   in Terraform state: $(cd "$d" && terraform state list 2>/dev/null | tr '\n' ' ' || true)"
  local pe=-
  if [ "$ae" = 0 ]; then
    (cd "$d" && timeout 300 terraform plan -detailed-exitcode -no-color > plan.log 2>&1); pe=$?
    echo "   second plan exit $pe (0 = no changes, 2 = changes, 1 = error): $(grep -m1 -E 'No changes|Plan:|Error' "$d/plan.log")"
  fi
  (cd "$d" && timeout 300 terraform destroy -auto-approve -no-color > destroy.log 2>&1); local de=$?
  echo "   destroy exit $de: $(grep -m1 -E 'Destroy complete|Error' "$d/destroy.log")"
  local left=no; aws s3api head-bucket --bucket "$b" >/dev/null 2>&1 && left=yes
  echo "   bucket left after destroy: $left"
  if [ "$left" = yes ]; then
    aws s3 rb "s3://$b" --force 2>&1 | sed 's/^/   aws s3 rb: /'
    echo "   bucket exists after aws s3 rb: $(aws s3api head-bucket --bucket "$b" >/dev/null 2>&1 && echo yes || echo no)"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$ver" "$ie" "$ae" "$ex" "$pe" "$de" "$left" "${e:--}" >> "$OUT/results.tsv"
  cp "$d/apply.log" "$OUT/case$id-apply.log" 2>/dev/null || true
}

# Reply check for aws/aws-emulator#56, on the newest emulator build the installer gives.
# 1-3: the reporter's provider versions (6.22.0 works, 6.23.0 and 6.73.0 fail). 4: newest 6.x, no change.
tcase 1 6.22.0
tcase 2 6.23.0
tcase 3 6.73.0
tcase 4 "$LATEST"

# 5-7: the published article's test-only workaround (S3 Control endpoint on localhost, hosts entry, TLS checks off).
WA='  insecure = true
  endpoints {
    s3control = "https://localhost:9297"
  }'
ACCT=$(aws sts get-caller-identity --query Account --output text 2>/dev/null)
echo; echo "== before the hosts entry: $ACCT.localhost resolves to: $(getent hosts "$ACCT.localhost" || echo nothing)"
echo "127.0.0.1 $ACCT.localhost" >> /etc/hosts
echo "== /etc/hosts entry added for cases 5-7: 127.0.0.1 $ACCT.localhost"
tcase 5 6.23.0 "$WA"
tcase 6 6.73.0 "$WA"
tcase 7 "$LATEST" "$WA"

echo; echo "== RESULTS"; column -t -s $'\t' "$OUT/results.tsv" | sed 's/^/   /'
echo; echo "== done $(date -u +%FT%TZ)"
