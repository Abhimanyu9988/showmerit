#!/usr/bin/env bash
# Copy what is in the emulator to plain files, for data that no script can recreate: S3 objects and DynamoDB items.
# Queue messages are not exported.
set -euo pipefail
cd /lab; . ./env.sh
rm -rf /tmp/export; mkdir -p /tmp/export
aws s3 sync "s3://$BUCKET" /tmp/export/s3 --only-show-errors
aws dynamodb describe-table --table-name $TABLE --output json > /tmp/export/table.json
aws dynamodb scan --table-name $TABLE --output json > /tmp/export/items.json
