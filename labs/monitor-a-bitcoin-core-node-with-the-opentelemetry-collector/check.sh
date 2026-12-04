#!/usr/bin/env bash
# One command, on your laptop: start two Bitcoin Core regtest nodes, two exporters and an OpenTelemetry Collector in
# Docker, run every step, read what the Collector recorded, remove the containers.
# Needs Docker and python3. No cloud account, no real bitcoin. About 4 minutes.
# Optional: export SPLUNK_ACCESS_TOKEN and SPLUNK_REALM first to also send the metrics to Splunk Observability Cloud.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker python3; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
docker info >/dev/null 2>&1 || { echo "Docker isn't running"; exit 1; }
OUT=${OUT:-evidence/local} bash run.sh
