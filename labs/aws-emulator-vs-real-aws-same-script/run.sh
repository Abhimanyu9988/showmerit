#!/usr/bin/env bash
# The same AWS CLI script against AWS Emulator or real AWS (TARGET=emulator | aws). Each case records what came back:
# exit code, error code, and the value the case reads. Compare evidence/emulator and evidence/aws side by side.
#
# TARGET=emulator: run inside the container check.sh starts (the emulator must already be up on 127.0.0.1:9297).
# TARGET=aws: uses your normal AWS credentials; creates resources with a random suffix in AWS_REGION and deletes them.
set -uo pipefail
TARGET=${TARGET:-emulator}
OUT=${OUT:-evidence/$TARGET}
mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
R=${AWS_REGION:-us-east-1}; export AWS_REGION=$R AWS_DEFAULT_REGION=$R AWS_PAGER=""
SUF=$(head -c4 /dev/urandom | od -An -tx1 | tr -d ' \n')
B=emu-lab-$SUF; B2=emu-lab-eu-$SUF; Q=emu-lab-$SUF; T=emu-lab-$SUF; U=emu-lab-$SUF; F=emu-lab-$SUF
printf 'case\twhat\texit\terror_code\tvalue\n' > "$OUT/results.tsv"

echo "== versions"
echo "   target: $TARGET | region: $R | $(aws --version 2>&1)"
[ "$TARGET" = emulator ] && echo "   $(aws-emulator -v 2>&1 | head -1)"
echo "   account: $(aws sts get-caller-identity --query Account --output text 2>&1)"
echo "   started $(date -u +%FT%TZ)"

# rec <id> <what> <value> <exit> <output>: error code is the text in (Parens) from the CLI's error line
rec() {
  local code; code=$(echo "$5" | grep -oE 'An error occurred \(([A-Za-z0-9.]+)\)' | head -1 | sed 's/.*(\(.*\))/\1/')
  [ -z "$code" ] && echo "$5" | grep -qiE '501|not implemented' && code=NotImplemented
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$4" "${code:--}" "$3" >> "$OUT/results.tsv"
  echo; echo "== CASE $1: $2"; echo "   exit $4 | error ${code:--} | value: $3"
  [ "$4" != 0 ] && echo "   said: $( (echo "$5" | grep -m1 'An error occurred' || echo "$5" | grep -v '^$' | tail -1) | cut -c1-260)"
}
run() { out=$("$@" 2>&1); rc=$?; }

# 1 S3 round trip
echo hello > /tmp/hello.txt
run aws s3api create-bucket --bucket "$B"; cb=$rc
aws s3api put-object --bucket "$B" --key hello.txt --body /tmp/hello.txt >/dev/null 2>&1; po=$?
v=$(aws s3api list-objects-v2 --bucket "$B" --query 'length(Contents || `[]`)' --output text 2>&1)
rec 1 "S3: create bucket, put an object, list it" "create=$cb put=$po objects=$v" $rc "$out"

# 2 presigned URL that expired
url=$(aws s3 presign "s3://$B/hello.txt" --expires-in 5 2>&1); sleep 10
code=$(curl -s -o /tmp/p.txt -w '%{http_code}' ${CURL_CA:+--cacert "$CURL_CA"} "$url"); body=$(grep -oE '<Code>[^<]+' /tmp/p.txt | cut -c7-)
rec 2 "S3: presigned GET URL, 5 s expiry, fetched after 10 s" "http=$code body_code=${body:--}" 0 ""

# 3 an explicit Deny policy on the caller's own user
run aws iam create-user --user-name "$U"
aws iam put-user-policy --user-name "$U" --policy-name deny-s3 --policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Deny","Action":"s3:*","Resource":"*"}]}' >/dev/null 2>&1
keys=$(aws iam create-access-key --user-name "$U" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text 2>/dev/null)
sleep ${IAM_WAIT:-15}   # real IAM keys take a few seconds to work
run env -u AWS_PROFILE AWS_ACCESS_KEY_ID="${keys%%	*}" AWS_SECRET_ACCESS_KEY="${keys##*	}" AWS_SHARED_CREDENTIALS_FILE=/dev/null \
  aws s3api put-object --bucket "$B" --key denied.txt --body /tmp/hello.txt
rec 3 "IAM: user whose only policy is Deny s3:*, puts an object" "put_exit=$rc" $rc "$out"

# 4 SQS visibility timeout
QU=$(aws sqs create-queue --queue-name "$Q" --query QueueUrl --output text 2>&1)
aws sqs send-message --queue-url "$QU" --message-body one >/dev/null 2>&1
n1=$(aws sqs receive-message --queue-url "$QU" --visibility-timeout 5 --query 'length(Messages || `[]`)' --output text 2>&1)
n2=$(aws sqs receive-message --queue-url "$QU" --query 'length(Messages || `[]`)' --output text 2>&1)
sleep 7
run aws sqs receive-message --queue-url "$QU" --wait-time-seconds 5 --attribute-names ApproximateReceiveCount --query 'Messages[0].Attributes.ApproximateReceiveCount' --output text
rec 4 "SQS: receive with 5 s visibility, receive again at once, then after 7 s" "first=$n1 at_once=$n2 after_7s_receive_count=$out" $rc "$out"

# 5 DynamoDB conditional write
aws dynamodb create-table --table-name "$T" --attribute-definitions AttributeName=id,AttributeType=S --key-schema AttributeName=id,KeyType=HASH --billing-mode PAY_PER_REQUEST >/dev/null 2>&1
aws dynamodb wait table-exists --table-name "$T" 2>/dev/null
aws dynamodb put-item --table-name "$T" --item '{"id":{"S":"order-1"}}' --condition-expression 'attribute_not_exists(id)' >/dev/null 2>&1; first=$?
run aws dynamodb put-item --table-name "$T" --item '{"id":{"S":"order-1"}}' --condition-expression 'attribute_not_exists(id)'
rec 5 "DynamoDB: the same conditional put twice (attribute_not_exists)" "first_exit=$first second_exit=$rc" $rc "$out"

# 6 S3 bucket name already taken in this account, other Region
run aws s3api create-bucket --bucket "$B" --region eu-west-1 --create-bucket-configuration LocationConstraint=eu-west-1
rec 6 "S3: create the same bucket name again, in eu-west-1" "exit=$rc" $rc "$out"

# 7 SQS-triggered Lambda whose timeout is longer than the queue's visibility timeout
printf 'def handler(e, c):\n    return "ok"\n' > /tmp/index.py; (cd /tmp && rm -f fn.zip && python3 -c "import zipfile; z=zipfile.ZipFile('fn.zip','w'); z.write('index.py'); z.close()")
ROLE=$(aws iam create-role --role-name "$F" --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' --query Role.Arn --output text 2>/dev/null)
aws iam attach-role-policy --role-name "$F" --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole >/dev/null 2>&1
sleep ${IAM_WAIT:-15}
aws lambda create-function --function-name "$F" --runtime python3.12 --handler index.handler --role "$ROLE" --zip-file fileb:///tmp/fn.zip --timeout 120 >/dev/null 2>&1; fc=$?
aws lambda wait function-active-v2 --function-name "$F" 2>/dev/null
QA=$(aws sqs get-queue-attributes --queue-url "$QU" --attribute-names QueueArn --query Attributes.QueueArn --output text 2>/dev/null)
run aws lambda create-event-source-mapping --function-name "$F" --event-source-arn "$QA" --batch-size 1
UUID=$(echo "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("UUID",""))' 2>/dev/null)
rec 7 "Lambda: timeout 120 s, SQS trigger on a queue with the default 30 s visibility" "create_function_exit=$fc mapping_exit=$rc" $rc "$out"

# 8 cleanup, and an operation count of what the emulator didn't implement
echo; echo "== CLEANUP"
[ -n "$UUID" ] && aws lambda delete-event-source-mapping --uuid "$UUID" >/dev/null 2>&1
aws lambda delete-function --function-name "$F" >/dev/null 2>&1
aws iam detach-role-policy --role-name "$F" --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole >/dev/null 2>&1
aws iam delete-role --role-name "$F" >/dev/null 2>&1
for k in $(aws iam list-access-keys --user-name "$U" --query 'AccessKeyMetadata[].AccessKeyId' --output text 2>/dev/null); do aws iam delete-access-key --user-name "$U" --access-key-id "$k" >/dev/null 2>&1; done
aws iam delete-user-policy --user-name "$U" --policy-name deny-s3 >/dev/null 2>&1; aws iam delete-user --user-name "$U" >/dev/null 2>&1
aws dynamodb delete-table --table-name "$T" >/dev/null 2>&1
aws sqs delete-queue --queue-url "$QU" >/dev/null 2>&1
aws s3 rb "s3://$B" --force >/dev/null 2>&1
echo "   left over: bucket $(aws s3api head-bucket --bucket "$B" >/dev/null 2>&1 && echo yes || echo no), user $(aws iam get-user --user-name "$U" >/dev/null 2>&1 && echo yes || echo no), role $(aws iam get-role --role-name "$F" >/dev/null 2>&1 && echo yes || echo no)"

echo; echo "== RESULTS"; column -t -s $'\t' "$OUT/results.tsv" | sed 's/^/   /'
echo; echo "== done $(date -u +%FT%TZ)"
