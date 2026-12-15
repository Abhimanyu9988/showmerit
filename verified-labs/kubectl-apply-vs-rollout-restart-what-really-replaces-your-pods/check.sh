#!/usr/bin/env bash
# One command, on your laptop: make a throwaway kind cluster, run every step, delete the cluster.
# Needs Docker, kind, kubectl and jq. No cloud account. Set KEEP=1 to keep the cluster afterwards.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl jq; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
kind get clusters 2>/dev/null | grep -qx apply-lab || kind create cluster --name apply-lab --image kindest/node:v1.34.0 --config kind.yaml --wait 120s
kubectl config use-context kind-apply-lab >/dev/null
OUT=${OUT:-evidence/local} bash run.sh
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name apply-lab
# The article's result: how many of the 3 pods each of the 10 steps replaced. Anything else fails.
got=$(tail -n +2 "${OUT:-evidence/local}/results.tsv" | cut -f8 | paste -sd' ' -)
[ "$got" = "0 0 0 3 3 3 3 0 0 3" ] || { echo "CHECK FAILED: pods replaced per step: expected 0 0 0 3 3 3 3 0 0 3, got: $got"; exit 1; }
