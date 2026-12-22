#!/usr/bin/env bash
# Five apps broken five ways in a throwaway kind cluster. Claude Code looks with a read-only account and hands back the fix.
#   CLAUDE_LAB_API_KEY=... bash check.sh     needs Docker, node and python3; use a key with a spend limit
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); W=$(mktemp -d); IMG=python:3.13-alpine
[ -n "${CLAUDE_LAB_API_KEY:-}" ] || { echo "cannot run here: CLAUDE_LAB_API_KEY"; exit 1; }
mkdir -p "$W/bin" "$W/npm" "$W/claude"; export PATH="$W/npm/bin:$W/bin:$PATH"
curl -sSLo "$W/bin/kind" https://github.com/kubernetes-sigs/kind/releases/download/v0.30.0/kind-linux-amd64; curl -sSLo "$W/bin/kubectl" https://dl.k8s.io/release/v1.34.1/bin/linux/amd64/kubectl; chmod +x "$W"/bin/*
env -u CLAUDE_LAB_API_KEY npm install -g --silent --prefix "$W/npm" @anthropic-ai/claude-code@2.1.355
# The key reaches Claude Code through a file, so it is not in the environment of the commands Claude runs.
( umask 077; printf %s "$CLAUDE_LAB_API_KEY" > "$W/key"; printf '{"apiKeyHelper": "cat %s"}' "$W/key" > "$W/settings.json" ); export CLAUDE_SETTINGS="$W/settings.json"
export ADMIN_KUBECONFIG="$W/admin.conf" READONLY_KUBECONFIG="$W/readonly.conf" CLAUDE_HOME="$W/claude"
kind create cluster --name shop --image kindest/node:v1.34.0 --kubeconfig "$ADMIN_KUBECONFIG" --wait 120s
for i in 1 2 3; do docker exec shop-control-plane crictl pull docker.io/library/$IMG && break; [ $i = 3 ] && { echo "the app image could not be pulled"; exit 1; }; sleep 15; done
A="kubectl --kubeconfig $ADMIN_KUBECONFIG"; $A apply -f readonly.yaml >/dev/null; sleep 2; TOKEN=$($A create token claude-readonly --duration=3h)
$A config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$W/ca.crt"; SERVER=$($A config view --minify -o jsonpath='{.clusters[0].cluster.server}')
R="kubectl --kubeconfig $READONLY_KUBECONFIG"; $R config set-cluster shop --server="$SERVER" --certificate-authority="$W/ca.crt" --embed-certs=true >/dev/null; $R config set-credentials claude --token="$TOKEN" >/dev/null; $R config set-context shop --cluster=shop --user=claude >/dev/null; $R config use-context shop >/dev/null
{ claude --version; kubectl version --client; echo "read-only account may delete pods: $($R auth can-i delete pods -A || true)"; echo "read-only account may patch deployments: $($R auth can-i patch deployments -A || true)"; echo "read-only account may read secrets: $($R auth can-i get secrets -A || true)"; date -u; } 2>/dev/null | tee "$OUT/versions.txt"
RC=0; env -u CLAUDE_LAB_API_KEY python3 run.py "$OUT" 2>&1 | tee "$OUT/run.log" || RC=$?
rm -f "$W/key"; kind delete cluster --name shop -q || true
exit $RC
