#!/usr/bin/env bash
# One command, on your laptop or a CI runner: builds kind node images for Kubernetes 1.37.4 and 1.38.0-rc.1 from the
# official release files, runs every check in run.sh on throwaway clusters, and deletes the clusters.
# Needs Docker, curl and jq (kind and kubectl are downloaded into ./bin). No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local} bash run.sh
for c in $(./bin/kind get clusters 2>/dev/null); do case $c in k13*|g13*) ./bin/kind delete cluster --name "$c" ;; esac; done
