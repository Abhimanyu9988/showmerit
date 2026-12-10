#!/usr/bin/env bash
# One command, on your laptop: make a throwaway kind cluster, run every step, delete the cluster.
# Needs Docker, kind, kubectl, helm, jq, curl and Go. No cloud account. Set KEEP=1 to keep the cluster afterwards.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl helm jq curl go; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
kind get clusters 2>/dev/null | grep -qx i2gw-lab || kind create cluster --name i2gw-lab --wait 120s
kubectl config use-context kind-i2gw-lab >/dev/null
rc=0; OUT=${OUT:-evidence/local} bash run.sh || rc=$?
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name i2gw-lab
exit $rc
