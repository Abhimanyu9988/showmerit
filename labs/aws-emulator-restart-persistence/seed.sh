#!/usr/bin/env bash
# The test data: one bucket (100 small objects and one of 10 MiB), one queue (20 messages sent, 5 of them received and
# deleted), one table (50 items, one of them updated afterwards). Every call must succeed.
set -euo pipefail
cd /lab; . ./env.sh
F=/tmp/fixtures
if [ ! -d $F ]; then
  mkdir -p $F/small
  for i in $(seq -w 1 100); do echo "order $i" > "$F/small/$i.txt"; done
  python3 - <<'PY'
import json, random
random.seed(7)
open("/tmp/fixtures/big.bin", "wb").write(random.randbytes(10 * 1024 * 1024))
items = [{"PutRequest": {"Item": {"id": {"S": f"o{i:03d}"}, "status": {"S": "new"}, "total": {"N": str(i)}}}} for i in range(50)]
for n in range(0, 50, 25):
    json.dump({"orders": items[n:n + 25]}, open(f"/tmp/fixtures/items{n}.json", "w"))
for b in range(2):
    json.dump([{"Id": f"m{i}", "MessageBody": f"message {b * 10 + i}"} for i in range(10)], open(f"/tmp/fixtures/msgs{b}.json", "w"))
PY
fi
aws s3api create-bucket --bucket $BUCKET > /dev/null
aws s3 cp $F/small "s3://$BUCKET/small/" --recursive --only-show-errors
aws s3 cp $F/big.bin "s3://$BUCKET/big.bin" --only-show-errors
Q=$(aws sqs create-queue --queue-name $QUEUE --query QueueUrl --output text)
for b in 0 1; do aws sqs send-message-batch --queue-url "$Q" --entries file://$F/msgs$b.json > /dev/null; done
left=5
while [ $left -gt 0 ]; do
  for h in $(aws sqs receive-message --queue-url "$Q" --max-number-of-messages $left --query 'Messages[].ReceiptHandle' --output text); do
    [ "$h" = None ] && continue
    aws sqs delete-message --queue-url "$Q" --receipt-handle "$h"; left=$((left-1))
  done
done
aws dynamodb create-table --table-name $TABLE --attribute-definitions AttributeName=id,AttributeType=S \
  --key-schema AttributeName=id,KeyType=HASH --billing-mode PAY_PER_REQUEST > /dev/null
until [ "$(aws dynamodb describe-table --table-name $TABLE --query Table.TableStatus --output text)" = ACTIVE ]; do sleep 0.5; done
for n in 0 25; do
  u=$(aws dynamodb batch-write-item --request-items file://$F/items$n.json --query 'length(UnprocessedItems)' --output text)
  [ "$u" = 0 ] || { echo "unprocessed items: $u" >&2; exit 1; }
done
aws dynamodb update-item --table-name $TABLE --key '{"id":{"S":"o007"}}' --update-expression 'SET #s = :p' \
  --expression-attribute-names '{"#s":"status"}' --expression-attribute-values '{":p":{"S":"paid"}}'
