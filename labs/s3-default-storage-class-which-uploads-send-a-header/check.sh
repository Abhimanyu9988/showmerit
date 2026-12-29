#!/usr/bin/env bash
# Which upload tools send an x-amz-storage-class header when you set no storage class? S3 lets a bucket default to
# Intelligent-Tiering, and AWS says that default applies only to writes without that header. A small local recorder stands in for
# S3 and writes down the header each tool sends. No AWS account, no real bucket. Needs Docker, python3 and curl.
# Every tool also runs once with STANDARD_IA asked for, as a control: the recorder must see it, or the "-" proves nothing.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
SRC=$PWD; W=$(mktemp -d); trap 'kill $REC 2>/dev/null; rm -rf "$W" 2>/dev/null || true' EXIT
cp up.py up.mjs main.tf "$W"; cd "$W"
head -c 1000000 /dev/zero > small.bin; head -c 104857600 /dev/zero > big.bin; mkdir d; head -c 1000 /dev/zero > d/a; chmod -R a+rwX .
export AWS_ACCESS_KEY_ID=lab AWS_SECRET_ACCESS_KEY=lab AWS_DEFAULT_REGION=eu-central-1 AWS_REGION=eu-central-1
E=http://127.0.0.1:9555; : > w.tsv; python3 "$SRC/recorder.py" 9555 "$W/w.tsv" & REC=$!
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=127.0.0.1 -keyout k.pem -out c.pem 2>/dev/null
python3 "$SRC/recorder.py" 9556 "$W/w.tsv" c.pem k.pem & REC="$REC $!"; sleep 1
R="$OUT/results.tsv"; printf 'tool\tversion\tdoes\trequest\theader_with_no_class_set\theader_when_STANDARD_IA_asked\n' > "$R"; bad=0
t() { # tool, version, what it does, command, then the extra words that ask for STANDARD_IA
  local tool=$1 v=$2 what=$3 cmd=$4 ask=$5 a b op
  : > w.tsv; timeout 300 bash -c "$cmd" > o1 2>&1 || { echo "FAILED: $tool $what"; tail -25 o1; bad=1; }
  op=$(cut -f1 w.tsv | sort -u | paste -sd+); a=$(cut -f2 w.tsv | sort -u | paste -sd+)
  : > w.tsv; timeout 300 bash -c "$cmd $ask" > o2 2>&1 || { echo "FAILED control: $tool $what"; tail -5 o2; bad=1; }
  b=$(cut -f2 w.tsv | sort -u | paste -sd+)
  [ -n "$a" ] && [ "$b" = STANDARD_IA ] || { echo "CONTROL FAILED: $tool $what: '$a' then '$b'"; bad=1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$tool" "$v" "$what" "$op" "$a" "$b" | tee -a "$R"
}
D="docker run --rm --network host -v $W:/w -w /w -e AWS_ACCESS_KEY_ID -e AWS_SECRET_ACCESS_KEY -e AWS_DEFAULT_REGION -e AWS_REGION"
for i in amazon/aws-cli rclone/rclone hashicorp/terraform node:24 python:3.14; do for n in 1 2 3; do docker pull -q $i >/dev/null && break; sleep 10; done; done

v=$($D amazon/aws-cli --version | cut -d' ' -f1 | cut -d/ -f2); A="$D amazon/aws-cli --endpoint-url $E"
t "AWS CLI" $v "s3 cp, 1 MB" "$A s3 cp --no-progress small.bin s3://lab/s" "--storage-class STANDARD_IA"
t "AWS CLI" $v "s3 cp, 100 MB (multipart)" "$A s3 cp --no-progress big.bin s3://lab/b" "--storage-class STANDARD_IA"
t "AWS CLI" $v "s3 cp, bucket to bucket" "$A s3 cp s3://lab/src/small s3://lab/c" "--storage-class STANDARD_IA"
t "AWS CLI" $v "s3 sync" "$A s3 sync --no-progress d s3://lab/d" "--storage-class STANDARD_IA"
python3 -m venv venv && venv/bin/pip -q install boto3 s3cmd; P=$W/venv/bin
v=$($P/python -c 'import boto3; print(boto3.__version__)')
t boto3 $v "put_object" "$P/python up.py $E put" STANDARD_IA
t boto3 $v "upload_file, 1 MB" "$P/python up.py $E small" STANDARD_IA
t boto3 $v "upload_file, 100 MB (multipart)" "$P/python up.py $E big" STANDARD_IA
t boto3 $v "copy" "$P/python up.py $E copy" STANDARD_IA
$D node:24 npm i --silent --no-fund --no-audit @aws-sdk/client-s3 @aws-sdk/lib-storage >/dev/null 2>&1
v=$($D node:24 node -p 'JSON.parse(require("fs").readFileSync("node_modules/@aws-sdk/client-s3/package.json")).version')
t "AWS SDK for JavaScript" $v "PutObject" "$D node:24 node up.mjs $E put" STANDARD_IA
t "AWS SDK for JavaScript" $v "lib-storage Upload, 20 MB (multipart)" "$D node:24 node up.mjs $E big" STANDARD_IA
v=$($P/s3cmd --version | awk '{print $3}'); S="$P/s3cmd --no-ssl --host=127.0.0.1:9555 --host-bucket=127.0.0.1:9555 --access_key=lab --secret_key=lab"
t s3cmd $v "put, 1 MB" "$S put small.bin s3://lab/s" "--storage-class=STANDARD_IA"
t s3cmd $v "put, 100 MB (multipart)" "$S put big.bin s3://lab/b" "--storage-class=STANDARD_IA"
v=$($D rclone/rclone version | awk 'NR==1{print $2}'); C="$D rclone/rclone --config /dev/null --ignore-times --s3-provider AWS --no-check-certificate --s3-endpoint https://127.0.0.1:9556 --s3-env-auth --s3-region eu-central-1 --s3-force-path-style --s3-no-check-bucket"
t rclone $v "copyto, 1 MB" "$C copyto small.bin :s3:lab/s" "--s3-storage-class STANDARD_IA"
t rclone $v "copyto, 100 MB, multipart from 50 MB" "$C --s3-upload-cutoff 50M copyto big.bin :s3:lab/b" "--s3-storage-class STANDARD_IA"
$D hashicorp/terraform init -no-color >/dev/null 2>&1
v=$(grep -m1 -A1 hashicorp/aws .terraform.lock.hcl | grep version | cut -d'"' -f2)
T="rm -f terraform.tfstate* 2>/dev/null; $D hashicorp/terraform apply -no-color -auto-approve -refresh=false -var endpoint=$E"
t "Terraform AWS provider" "$v" "aws_s3_object" "$T" "-var class=STANDARD_IA"
echo; column -t -s $'\t' "$R"; $D --entrypoint sh node:24 -c 'rm -rf /w/node_modules /w/.terraform /w/*.tfstate*' 2>/dev/null
date -u +"end %FT%TZ"; [ $bad = 0 ] && echo "LAB PASSED" || { echo "LAB FAILED"; exit 1; }
