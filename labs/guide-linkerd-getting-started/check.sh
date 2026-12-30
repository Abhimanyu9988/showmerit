#!/usr/bin/env bash
# Follows Linkerd's "Getting Started" page word for word, in order, on a throwaway kind cluster: CLI install (edge),
# Gateway API (the page's Step 2 sends you to the "Gateway API support" page: its check, then its install command),
# linkerd check --pre, install CRDs and control plane, linkerd check, Emojivoto, port-forward, inject, check --proxy,
# viz extension, linkerd check, viz dashboard.
# Guide: https://linkerd.io/docs/getting-started/ (live page read 30 Dec 2026; it shows LINKERD2_VERSION=edge-26.12.5)
#   and https://linkerd.io/docs/features/gateway-api/ (live page read 30 Dec 2026, same two commands as the source).
# Source read: linkerd/website main a3ad34f (21 Dec 2026):
#   linkerd.io/content/2-edge/getting-started/_index.md blob d58ccee (last changed 77e6a23, 25 Jun 2026, #2135)
#   linkerd.io/content/2-edge/features/gateway-api.md blob f8a26d3 (last changed c0ed593, 14 Dec 2026, #2179:
#   "bump GWAPI supported version", now v1.6.3). Copies in guide-as-read/.
# blocks.py [ours] cuts the ```bash blocks into single files and puts in the edge version the live page shows for
# {{< edge-version >}}; each block runs as written. Anything marked [ours] is not in the guide: the kind cluster,
# a 300 s cap per command, running the two "leave it running" commands (port-forward, dashboard &) in the background,
# curl in place of "visit http://localhost:8080" and the dashboard in a browser, reading what is on the cluster, and
# the clean-up. No cloud, no secrets.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kind kubectl curl python3; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

EDGE=edge-26.12.5   # what the live page shows for {{< edge-version >}} on 30 Dec 2026
CMDS=$(mktemp -d)
{ python3 blocks.py guide-as-read/getting-started.md "$CMDS" gs edge-version=$EDGE
  python3 blocks.py guide-as-read/gateway-api.md "$CMDS" gw; } | tee "$OUT/commands.tsv"
[ "$(wc -l < "$OUT/commands.tsv")" = 17 ] || { echo "LAB INCOMPLETE: expected 17 commands"; exit 1; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-500; }
show() { echo; echo "## $1 ($(date -u +%T))"; sed 's/^/$ /' "$CMDS/$1.sh"; }
# run ID: print the guide's command, run it as written (300 s cap [ours]), keep its output and exit code
run() { show "$1"; timeout 300 bash "$CMDS/$1.sh" > "$OUT/$1.txt" 2>&1; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
# src ID: a block with `export` in it runs in this shell, as in a reader's terminal (no cap)
src() { show "$1"; . "$CMDS/$1.sh" > "$OUT/$1.txt" 2>&1; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$(grep -v '^#' "$CMDS/$1.sh" 2>/dev/null | head -1 || echo "$1")" "$2" "$3" "$4" >> "$OUT/steps.tsv"
  echo "-> guide says: $3"; echo "-> happened:   $4"; }
said() { one < "$OUT/$1.txt"; }
step() { run "$1"; note "$1" "$RC" "$2" "exit $RC; $(said "$1")"; }
web() { curl -s -m 10 -o "$OUT/$1.body" -w '%{http_code}' "$2"; }   # [ours] a browser visit, as curl

echo "guide: https://linkerd.io/docs/getting-started/ + https://linkerd.io/docs/features/gateway-api/"
echo "read: 2026-12-30, linkerd/website main a3ad34f, getting-started blob d58ccee, gateway-api blob f8a26d3"
echo "run started $(date -u +%FT%TZ)"
{ kind version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; . /etc/os-release; echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; } 2>&1 | tee "$OUT/versions.txt"

echo; echo "## [ours] kind create cluster"
kind create cluster || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
kubectl wait --for=condition=Ready node --all --timeout=180s
WORK=$(mktemp -d); cd "$WORK"

# ---------- Step 0 and 1
step gs1 'output with both a Client Version and Server Version'
src gs2; note gs2 "$RC" 'the CLI for the given edge version is downloaded' "exit $RC; $(said gs2)"
src gs3; note gs3 "$RC" 'linkerd is on the PATH' "exit $RC; $(command -v linkerd || echo 'linkerd not found')"
step gs4 'the CLI version, and also Server version: unavailable'
grep -q "$EDGE" "$OUT/gs4.txt" && echo "[ours] CLI is $EDGE" | tee -a "$OUT/versions.txt"
linkerd version --client 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Step 2 (the Gateway API page)
step gw1 'Not Found error if the Gateway API is not installed, else its version'
step gw2 'Gateway API v1.6.3 standard CRDs created'
kubectl get crds/httproutes.gateway.networking.k8s.io -o "jsonpath={.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}" > "$OUT/gw-after.txt" 2>&1
note gw-ours-after - '(the page check again, after install) 1.6.3, inside 2.20 range 1.2.1 - 1.6.3' "$(one < "$OUT/gw-after.txt")"
kubectl get crd -o name | grep gateway.networking.k8s.io | tee "$OUT/gw-crds.txt"

# ---------- Step 3 and 4
step gs5 'all pre-install checks pass'
step gs6 'Linkerd CRDs created'
step gs7 'control plane resources created'
kubectl get deploy -n linkerd -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[*].image}{"\n"}{end}' 2>&1 | tee -a "$OUT/versions.txt"
step gs8 'waits for the control plane, then all checks pass'
kubectl get pods -n linkerd -o wide 2>&1 | tee "$OUT/linkerd-pods.txt"

# ---------- Step 5
step gs9 'Emojivoto installed into the emojivoto namespace'
kubectl -n emojivoto wait --for=condition=Available deploy --all --timeout=300s 2>&1 | tee "$OUT/emojivoto-ready.txt"   # [ours]
show gs10; echo "[ours] runs in the background, as in its own terminal"
bash "$CMDS/gs10.sh" > "$OUT/gs10.txt" 2>&1 & PF=$!
sleep 5; C1=$(web visit1 http://localhost:8080/); A1=$(web list1 http://localhost:8080/api/list)
note gs10 - 'visit http://localhost:8080: you should see Emojivoto' "port-forward $(kill -0 $PF 2>/dev/null && echo running || echo stopped); GET / -> $C1 ($(grep -o '<title>[^<]*' "$OUT/visit1.body")); GET /api/list -> $A1 ($(head -c 120 "$OUT/list1.body"))"
D1=$(web donut1 'http://localhost:8080/api/vote?choice=:doughnut:')
note gs10-donut - 'vote for the donut: a 404 page (on purpose)' "GET /api/vote?choice=:doughnut: -> $D1"
step gs11 'each deployment is re-applied with the inject annotation; a rolling deploy adds the proxy'
step gs12 'data plane checks pass'
kubectl -n emojivoto get pods -o wide 2>&1 | tee "$OUT/emojivoto-pods.txt"
note gs12-ours-pods - '(ours) every Emojivoto pod has the proxy (2/2)' "$(kubectl -n emojivoto get pods --no-headers 2>&1 | awk '{print $1, $2, $3}' | one)"
sleep 2; C2=$(web visit2 http://localhost:8080/)
note gs12-visit - 'visit http://localhost:8080 again: Emojivoto in all its meshed glory' "same port-forward as before: $(kill -0 $PF 2>/dev/null && echo running || echo stopped); GET / -> $C2; port-forward said: $(tail -3 "$OUT/gs10.txt" | one)"
if [ "$C2" != 200 ]; then   # [ours] tell a dead port-forward from a broken app: a fresh port-forward
  kill $PF 2>/dev/null; kubectl -n emojivoto port-forward svc/web-svc 8080:80 > "$OUT/pf-ours-2.txt" 2>&1 & PF=$!
  sleep 5; C3=$(web visit3 http://localhost:8080/)
  note gs12-ours-fresh - '(ours, new port-forward) Emojivoto answers' "GET / -> $C3"
fi

# ---------- Step 6
step gs13 'viz extension resources created'
step gs14 'all checks pass, viz included'
show gs15; echo "[ours] runs in the background, as the & on the page does"
bash "$CMDS/gs15.sh" > "$OUT/gs15.txt" 2>&1
sleep 15; cat "$OUT/gs15.txt"
URL=$(grep -o 'http://localhost:[0-9]*' "$OUT/gs15.txt" | head -1)
CD=$( [ -n "$URL" ] && web dash1 "$URL" || echo none)
note gs15 - 'the Linkerd dashboard opens' "said: $(said gs15); GET ${URL:-no URL} -> $CD ($(grep -o '<title>[^<]*' "$OUT/dash1.body" 2>/dev/null))"
sleep 30; linkerd viz stat deploy -n emojivoto > "$OUT/viz-stat.txt" 2>&1; cat "$OUT/viz-stat.txt"   # [ours] the "extra credit"
note viz-ours-stat $? '(ours) live metrics for each Emojivoto component; one has a partial failure' "$(one < "$OUT/viz-stat.txt")"

linkerd version 2>&1 | tee -a "$OUT/versions.txt"
kubectl version 2>&1 | tee -a "$OUT/versions.txt"
echo; echo "## [ours] clean-up"
pkill -f 'linkerd viz dashboard' 2>/dev/null; kill $PF 2>/dev/null
kind delete cluster
echo "run finished $(date -u +%FT%TZ)"
cat "$OUT/steps.tsv"
