#!/usr/bin/env bash
# One command, on your laptop: make a throwaway kind cluster with metrics-server, run every config, delete the cluster.
# Needs Docker, kind, kubectl, jq, curl and python3. No cloud account. Set KEEP=1 to keep the cluster afterwards.
# The Argo CD Application reads app/ from GitHub at REVISION (default main).
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl jq curl python3; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
kind get clusters 2>/dev/null | grep -qx hpa-lab || kind create cluster --name hpa-lab --image kindest/node:v1.34.0 --config kind.yaml --wait 120s
kubectl config use-context kind-hpa-lab >/dev/null
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml >/dev/null
kubectl -n kube-system patch deploy metrics-server --type json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' >/dev/null
kubectl -n kube-system rollout status deploy/metrics-server --timeout=180s >/dev/null
OUT=${OUT:-evidence/local} bash fix-in-tags.sh
OUT=${OUT:-evidence/local} bash run.sh
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name hpa-lab
