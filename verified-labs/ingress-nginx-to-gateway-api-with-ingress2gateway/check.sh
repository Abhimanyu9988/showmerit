#!/usr/bin/env bash
# One command, on your laptop: make a throwaway kind cluster, run every step, delete the cluster.
# Needs Docker, kind, kubectl, helm, jq, curl and Go. No cloud account. Set KEEP=1 to keep the cluster afterwards.
set -euo pipefail
cd "$(dirname "$0")"
for t in docker kind kubectl helm jq curl go git; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
# The newest stable releases, read from the git tags: GitHub's API refuses shared runners that went over its hourly limit.
newest_tag() { git ls-remote --tags --refs "https://github.com/$1" | sed 's#.*refs/tags/##' | grep -E "^$2[0-9]+\.[0-9]+\.[0-9]+$" | sort -V | tail -1 || true; }
export NGINX_TAG=${NGINX_TAG:-$(newest_tag kubernetes/ingress-nginx controller-v)} EG_VERSION=${EG_VERSION:-$(newest_tag envoyproxy/gateway v)}
[ -n "$NGINX_TAG" ] && [ -n "$EG_VERSION" ] || { echo "cannot run here: couldn't read the release tags from GitHub"; exit 1; }
kind get clusters 2>/dev/null | grep -qx i2gw-lab || kind create cluster --name i2gw-lab --wait 120s
kubectl config use-context kind-i2gw-lab >/dev/null
rc=0; OUT=${OUT:-evidence/local} bash run.sh || rc=$?
# The article's result: 17 of 23 requests came back the same, and all 4 rewrite requests once fixed. Anything else fails.
got=$(awk -F'\t' 'FNR>1 {n[FILENAME]++; s[FILENAME]+=$7} END {for (i=1; i<ARGC; i++) printf "%d of %d ", s[ARGV[i]], n[ARGV[i]]}' "${OUT:-evidence/local}/converted.tsv" "${OUT:-evidence/local}/fixed.tsv" || true)
[ "$got" = "17 of 23 4 of 4 " ] || { echo "CHECK FAILED: expected 17 of 23 and 4 of 4, got: $got"; rc=1; }
[ "${KEEP:-0}" = 1 ] || kind delete cluster --name i2gw-lab
exit $rc
