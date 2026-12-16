#!/usr/bin/env bash
# Throwaway kind cluster, run the check, delete the cluster. Needs Docker, kind, kubectl, helm, jq, curl and Go.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl helm jq curl go; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
kind get clusters 2>/dev/null | grep -qx i2gw-reply || kind create cluster --name i2gw-reply --wait 120s
kubectl config use-context kind-i2gw-reply >/dev/null
rc=0; OUT=${OUT:-evidence/local} bash run.sh || rc=$?
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name i2gw-reply
exit $rc
