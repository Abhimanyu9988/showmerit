#!/usr/bin/env bash
# Put the exported files back into an empty emulator.
set -euo pipefail
cd /lab; . ./env.sh
aws s3api create-bucket --bucket $BUCKET > /dev/null
aws s3 sync /tmp/export/s3 "s3://$BUCKET" --only-show-errors
python3 - <<'PY'
import json
t = json.load(open("/tmp/export/table.json"))["Table"]
json.dump({"TableName": t["TableName"], "AttributeDefinitions": t["AttributeDefinitions"], "KeySchema": t["KeySchema"],
           "BillingMode": "PAY_PER_REQUEST"}, open("/tmp/export/create.json", "w"))
items = json.load(open("/tmp/export/items.json"))["Items"]
for n in range(0, len(items), 25):
    json.dump({t["TableName"]: [{"PutRequest": {"Item": i}} for i in items[n:n + 25]]}, open(f"/tmp/export/put{n:05d}.json", "w"))
PY
aws dynamodb create-table --cli-input-json file:///tmp/export/create.json > /dev/null
until [ "$(aws dynamodb describe-table --table-name $TABLE --query Table.TableStatus --output text)" = ACTIVE ]; do sleep 0.5; done
for f in /tmp/export/put*.json; do
  u=$(aws dynamodb batch-write-item --request-items "file://$f" --query 'length(UnprocessedItems)' --output text)
  [ "$u" = 0 ] || { echo "unprocessed items: $u" >&2; exit 1; }
done
