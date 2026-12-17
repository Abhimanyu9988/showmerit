#!/usr/bin/env bash
# One command, on your laptop or a CI runner: makes a throwaway kind cluster, runs every check in run.sh, deletes it.
# Needs Docker, kind, kubectl, jq, curl and python3 (the four Helm versions are downloaded into ./bin). No cloud account.
# The Argo CD Applications read charts/ from GitHub at REVISION (default main). Set KEEP=1 to keep the cluster.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl jq curl python3; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
kind get clusters 2>/dev/null | grep -qx helm-ref-lab || kind create cluster --name helm-ref-lab --image kindest/node:v1.34.0 --wait 120s
kubectl config use-context kind-helm-ref-lab >/dev/null
rc=0; OUT=${OUT:-evidence/local} bash run.sh || rc=$?
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name helm-ref-lab
exit $rc
