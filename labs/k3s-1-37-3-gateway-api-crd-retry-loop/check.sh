#!/usr/bin/env bash
# One command, on a Linux laptop or a CI runner: runs k3s in one privileged Docker container, upgrades it from v1.37.2 to
# v1.37.3, watches the gateway-api-crd loop, tries each way out on a copy of the same cluster, and deletes everything.
# Needs Docker, curl and jq. About 40 minutes, no cloud account. Your own clusters and kubeconfig are not touched.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker curl jq; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
rc=0; OUT=${OUT:-evidence/local} bash run.sh || rc=$?
docker rm -f k3slab-server k3slab-headlamp >/dev/null 2>&1 || true
docker volume ls -q | grep '^k3slab-' | xargs -r docker volume rm -f >/dev/null 2>&1 || true
docker network rm k3slab >/dev/null 2>&1 || true
exit $rc
