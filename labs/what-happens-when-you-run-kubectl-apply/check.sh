#!/usr/bin/env bash
# One command on your laptop: make a throwaway kind cluster, run every step, delete the cluster. Needs Docker, kind, kubectl, jq, python3.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl jq python3; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
kind get clusters 2>/dev/null | grep -qx apply-story || kind create cluster --name apply-story --image kindest/node:v1.34.0 --config kind.yaml --wait 120s
kubectl config use-context kind-apply-story >/dev/null
OUT=${OUT:-evidence/local} bash run.sh
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name apply-story
