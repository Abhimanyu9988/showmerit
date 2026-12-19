#!/usr/bin/env bash
# One line with what is there now. Full data reads: s3=101 big=ok sqs=15 ddb=50 o007=paid. A missing resource reads
# "gone"; the error text goes to stderr.
cd /lab; . ./env.sh
s3=$(aws s3 ls "s3://$BUCKET" --recursive 2>/tmp/e) && s3=$(printf '%s' "$s3" | grep -c .) || { s3=gone; grep . /tmp/e | head -1 >&2; }
big=gone
if aws s3api get-object --bucket $BUCKET --key big.bin /tmp/big.got > /dev/null 2>&1; then cmp -s /tmp/big.got /tmp/fixtures/big.bin && big=ok || big=differs; fi
if Q=$(aws sqs get-queue-url --queue-name $QUEUE --query QueueUrl --output text 2>/tmp/e); then
  sqs=$(aws sqs get-queue-attributes --queue-url "$Q" --attribute-names All --query 'Attributes.[ApproximateNumberOfMessages,ApproximateNumberOfMessagesNotVisible]' --output text | awk '{print $1 ($2 > 0 ? "+" $2 "hidden" : "")}')
else sqs=gone; grep . /tmp/e | head -1 >&2; fi
if n=$(aws dynamodb scan --table-name $TABLE --select COUNT --query Count --output text 2>/tmp/e); then
  st=$(aws dynamodb get-item --table-name $TABLE --key '{"id":{"S":"o007"}}' --query Item.status.S --output text)
else n=gone; st=gone; grep . /tmp/e | head -1 >&2; fi
echo "s3=$s3 big=$big sqs=$sqs ddb=$n o007=$st"
