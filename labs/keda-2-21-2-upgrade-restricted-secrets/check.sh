#!/usr/bin/env bash
# One command, on your laptop: two throwaway kind clusters, one after the other. Each gets KEDA 2.21.0 with three
# ScaledObjects that read the same metric with an API key from a Secret, then a Helm upgrade to 2.21.2.
#   cluster 1: KEDA's default install
#   cluster 2: permissions.operator.restrict.secret=true (KEDA_RESTRICT_SECRET_ACCESS=true)
# Needs Docker, kind, kubectl, helm and jq. No cloud account. Results land in evidence/local/.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl helm jq; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
export OUT=${OUT:-evidence/local}
mkdir -p "$OUT"; : > "$OUT/results.tsv"; : > "$OUT/run.log"
helm repo add kedacore https://kedacore.github.io/charts >/dev/null 2>&1 || true
helm repo update kedacore >/dev/null
for mode in default restricted; do
  kind delete cluster --name keda-lab >/dev/null 2>&1 || true
  kind create cluster --name keda-lab --wait 120s >/dev/null 2>&1
  kubectl config use-context kind-keda-lab >/dev/null
  MODE=$mode bash run.sh 2>&1 | tee -a "$OUT/run.log"
  kind delete cluster --name keda-lab >/dev/null 2>&1
done
echo "== results.tsv"; column -t -s "$(printf '\t')" "$OUT/results.tsv"
