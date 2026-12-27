#!/usr/bin/env bash
# Follows Istio's "Getting Started" (sidecar mode, Gateway API) word for word, in order, on a throwaway kind cluster.
# Guide: https://istio.io/latest/docs/setup/getting-started/ (live page read 27 Dec 2026: istio-1.32.2, Gateway API v1.7.0)
# Source read: guide-as-read/ = content/en/docs/setup/getting-started/index.md (blob 33879a2, the same on istio/istio.io
# master 4f82b276 and release-1.32 bb21194d of 24 Dec 2026), its generated snips.sh, the trace-generation boilerplate
# and data/args.yml of release-1.32 (full_version 1.32.2, k8s_gateway_api_version v1.7.0).
# Every guide command below is copied from snips.sh of release-1.32. Anything marked [ours] is not in the guide:
# the kind cluster (the page's prerequisite), waits, running the port-forward and dashboard in the background,
# and asking with curl what the page asks you to look at in a browser. Needs Docker, kind, kubectl. No cloud, no secrets.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kind kubectl curl; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-400; }

echo "guide: https://istio.io/latest/docs/setup/getting-started/"
echo "read: 2026-12-27, istio/istio.io release-1.32 bb21194d, index.md blob 33879a2"
echo "run started $(date -u +%FT%TZ)"
{ kind version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; . /etc/os-release; echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; } 2>&1 | tee "$OUT/versions.txt"

run 0 'kind create cluster'   # [ours] the page's prerequisite: "You will need a Kubernetes cluster ... you can use kind"
[ $RC = 0 ] || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
kubectl wait --for=condition=Ready node --all --timeout=180s; until kubectl get sa default >/dev/null 2>&1; do sleep 1; done   # [ours]
kubectl version 2>&1 | tee -a "$OUT/versions.txt"
WORK=$(mktemp -d); cd "$WORK"

# ---------- Download Istio
run 1 'curl -L https://istio.io/downloadIstio | sh -' 2>&1 | tee "$OUT/download.txt"
RC1=$(grep -o '^\[exit [0-9]*' "$OUT/download.txt" | tail -1 | tr -dc 0-9)
D=$(ls -d istio-*/ 2>/dev/null | head -1); D=${D%/}
note 1 'curl -L https://istio.io/downloadIstio | sh -' "$RC1" 'download and extract the latest release' "exit $RC1; directory: ${D:-none}"
[ -n "$D" ] || { echo "LAB INCOMPLETE: nothing downloaded"; exit 1; }
echo "istio download dir: $D" >> "$OUT/versions.txt"

run 2 "cd $D"   # the page: "For example, if the package is istio-1.32.2: cd istio-1.32.2"
note 2 "cd $D" $RC 'cd istio-1.32.2 (example); has samples/ and bin/istioctl' "exit $RC; samples/: $([ -d samples ] && echo yes || echo no); bin/istioctl: $([ -x bin/istioctl ] && echo yes || echo no)"

run 3 'export PATH=$PWD/bin:$PATH'
istioctl version --remote=false 2>&1 | tee -a "$OUT/versions.txt"
note 3 'export PATH=$PWD/bin:$PATH' $RC 'istioctl on the PATH' "$(command -v istioctl); $(istioctl version --remote=false 2>&1 | head -1)"

# ---------- Install Istio
run 4 'istioctl install -f samples/bookinfo/demo-profile-no-gateways.yaml -y' 2>&1 | tee "$OUT/istioctl-install.txt"
RC4=$(grep -o '^\[exit [0-9]*' "$OUT/istioctl-install.txt" | tail -1 | tr -dc 0-9)
note 4 'istioctl install -f samples/bookinfo/demo-profile-no-gateways.yaml -y' "$RC4" 'Istio core installed; Istiod installed; Installation complete; Made this installation the default for injection and validation.' "exit $RC4; $(grep -E 'installed|complete|default|rror' "$OUT/istioctl-install.txt" | one)"
kubectl get pods,svc -n istio-system 2>&1

run 5 'kubectl label namespace default istio-injection=enabled'
note 5 'kubectl label namespace default istio-injection=enabled' $RC 'namespace/default labeled' "exit $RC"

# ---------- Gateway API CRDs
run 6 'kubectl get crd gateways.gateway.networking.k8s.io &> /dev/null || \
{ kubectl kustomize "github.com/kubernetes-sigs/gateway-api/config/crd?ref=v1.7.0" | kubectl apply -f -; }'
CRDS=$(kubectl get crd -o name | grep -c 'gateway.networking.k8s.io')
note 6 'install Gateway API CRDs v1.7.0 if absent' $RC 'Gateway API CRDs installed' "exit $RC; $CRDS gateway.networking.k8s.io CRDs; bundle $(kubectl get crd gateways.gateway.networking.k8s.io -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}' 2>&1)"

# ---------- Deploy the sample application
run 7 'kubectl apply -f samples/bookinfo/platform/kube/bookinfo.yaml' 2>&1 | tee "$OUT/bookinfo-apply.txt"
RC7=$(grep -o '^\[exit [0-9]*' "$OUT/bookinfo-apply.txt" | tail -1 | tr -dc 0-9)
note 7 'kubectl apply -f samples/bookinfo/platform/kube/bookinfo.yaml' "$RC7" '14 lines: 4 services, 4 service accounts, 6 deployments created' "exit $RC7; $(grep -c ' created' "$OUT/bookinfo-apply.txt") created lines"

run 8 'kubectl get services'
note 8 'kubectl get services' $RC 'details, kubernetes, productpage, ratings, reviews (ClusterIP, 9080)' "$(kubectl get svc --no-headers | awk '{print $1"/"$2"/"$5}' | one)"

echo "[ours] the page's kubectl get pods shows them 2m40s old; first ask right away, then wait for the deployments"
kubectl get pods
T=$(date +%s); kubectl wait --for=condition=Available deploy --all -n default --timeout=600s; WRC=$?; echo "[ours] all deployments available after $(( $(date +%s)-T )) s (exit $WRC)"
run 9 'kubectl get pods'
note 9 'kubectl get pods' $RC 'six pods, READY 2/2, Running' "$(kubectl get pods --no-headers | awk '{print $1" "$2" "$3}' | sed 's/-[a-z0-9]*-[a-z0-9]* / /' | one)"

run 10 "kubectl exec \"\$(kubectl get pod -l app=ratings -o jsonpath='{.items[0].metadata.name}')\" -c ratings -- curl -sS productpage:9080/productpage | grep -o \"<title>.*</title>\"" 2>&1 | tee "$OUT/title.txt"
note 10 'kubectl exec ratings -- curl productpage | grep title' "$(grep -o '^\[exit [0-9]*' "$OUT/title.txt" | tr -dc 0-9)" '<title>Simple Bookstore App</title>' "$(grep -o '<title>.*</title>' "$OUT/title.txt" | head -1)"

# ---------- Open the application to outside traffic
run 11 'kubectl apply -f samples/bookinfo/gateway-api/bookinfo-gateway.yaml'
note 11 'kubectl apply -f samples/bookinfo/gateway-api/bookinfo-gateway.yaml' $RC 'gateway.../bookinfo-gateway created; httproute.../bookinfo created' "exit $RC"

run 12 'kubectl annotate gateway bookinfo-gateway networking.istio.io/service-type=ClusterIP --namespace=default'
note 12 'kubectl annotate gateway ... service-type=ClusterIP' $RC '(no output shown)' "exit $RC"

run 13 'kubectl get gateway'
FIRST=$(kubectl get gateway --no-headers | awk '{print $2" "$3" "$4}')
T=$(date +%s); kubectl wait --for=condition=Programmed gateway/bookinfo-gateway --timeout=300s; echo "[ours] Programmed after $(( $(date +%s)-T )) s more"
kubectl get gateway; kubectl get svc bookinfo-gateway-istio
note 13 'kubectl get gateway' $RC 'bookinfo-gateway, class istio, address bookinfo-gateway-istio.default.svc.cluster.local, PROGRAMMED True' "first ask: $FIRST; then $(kubectl get gateway --no-headers | awk '{print $2" "$3" "$4}'); service type $(kubectl get svc bookinfo-gateway-istio -o jsonpath='{.spec.type}' 2>&1)"
kubectl rollout status deploy/bookinfo-gateway-istio --timeout=300s   # [ours]

# ---------- Access the application
echo; echo "## step 14 ($(date -u +%T))"; echo '$ kubectl port-forward svc/bookinfo-gateway-istio 8080:80   [ours: in the background]'
kubectl port-forward svc/bookinfo-gateway-istio 8080:80 > "$OUT/port-forward.log" 2>&1 & PF=$!
sleep 5
curl -s -m 10 http://localhost:8080/productpage > "$OUT/productpage.html"; echo "HTTP body $(wc -c < "$OUT/productpage.html") bytes; $(grep -o '<title>.*</title>' "$OUT/productpage.html")"
# [ours] "If you refresh the page, you should see the book reviews and ratings changing": refresh 30 times.
# reviews-v1 shows no stars, v2 black stars, v3 red stars.
: > "$OUT/refresh.txt"
for i in $(seq 1 30); do h=$(curl -s -m 10 http://localhost:8080/productpage)
  if grep -q 'color="red"' <<<"$h"; then v=red; elif grep -q 'color="black"' <<<"$h"; then v=black; elif grep -q 'Reviewer1' <<<"$h"; then v=no-stars; else v=no-page; fi
  echo "$i $v $(grep -oE 'reviews-v[0-9]-[a-z0-9-]+' <<<"$h" | head -1)" >> "$OUT/refresh.txt"; done
KINDS=$(awk '{print $2}' "$OUT/refresh.txt" | sort | uniq -c | one)
note 14 'kubectl port-forward svc/bookinfo-gateway-istio 8080:80; open localhost:8080/productpage, refresh' 0 'Bookinfo page; reviews and ratings change on refresh' "title $(grep -o '<title>.*</title>' "$OUT/productpage.html"); 30 refreshes: $KINDS"

# ---------- View the dashboard
run 15 'kubectl apply -f samples/addons/kiali.yaml
kubectl rollout status deployment/kiali -n istio-system' 2>&1 | tee "$OUT/kiali-apply.txt"
note 15 'kubectl apply -f samples/addons/kiali.yaml; kubectl rollout status deployment/kiali -n istio-system' "$(grep -o '^\[exit [0-9]*' "$OUT/kiali-apply.txt" | tr -dc 0-9)" 'deployment "kiali" successfully rolled out' "$(grep -E 'rolled out|rror' "$OUT/kiali-apply.txt" | one)"
echo "[ours] what is in istio-system now (the text says Kiali 'along with Prometheus, Grafana, and Jaeger'):"
kubectl get deploy,svc -n istio-system

echo; echo "## step 16 ($(date -u +%T))"; echo '$ istioctl dashboard kiali   [ours: in the background]'
istioctl dashboard kiali > "$OUT/dashboard.log" 2>&1 & DB=$!
sleep 8; cat "$OUT/dashboard.log"
K=$(grep -oE 'http://localhost:[0-9]+/kiali' "$OUT/dashboard.log" | head -1); K=${K:-http://localhost:20001/kiali}
KC=$(curl -s -m 10 -o /dev/null -w '%{http_code}' "$K/"); echo "[ours] $K/ -> HTTP $KC"
note 16 'istioctl dashboard kiali' "$(kill -0 $DB 2>/dev/null && echo running || echo exited)" 'opens the Kiali dashboard' "$(head -c 300 "$OUT/dashboard.log" | one); $K/ HTTP $KC"

echo; echo "## step 17 ($(date -u +%T)): the tip under Graph, word for word"
echo "[ours] GATEWAY_URL as this page leaves it: '${GATEWAY_URL-<unset>}'"
echo '$ for i in $(seq 1 100); do curl -s -o /dev/null "http://$GATEWAY_URL/productpage"; done'
set +u   # [ours] a reader's shell does not stop on unset variables; neither does this step
for i in $(seq 1 100); do curl -s -o /dev/null "http://$GATEWAY_URL/productpage"; done; RC=$?
FAIL=0; for i in $(seq 1 100); do curl -s -o /dev/null "http://$GATEWAY_URL/productpage" || FAIL=$((FAIL+1)); done   # [ours] count
echo "[ours] the page's loop exit $RC; counting run: $FAIL of 100 curls failed"
curl -sS -o /dev/null "http://$GATEWAY_URL/productpage"; echo "[ours] the same curl without -s: exit $?"
set -u
note 17 'for i in $(seq 1 100); do curl -s -o /dev/null "http://$GATEWAY_URL/productpage"; done' $RC 'sends 100 requests to productpage' "GATEWAY_URL '${GATEWAY_URL-<unset>}'; $FAIL of 100 curls failed; loop exit $RC"

# The Graph view (namespace default) asks Kiali's API for this graph. [ours]
graph() { curl -s -m 30 "$K/api/namespaces/graph?duration=600s&graphType=versionedApp&namespaces=default&injectServiceNodes=true" > "$OUT/graph-$1.json"; python3 - "$OUT/graph-$1.json" <<'PY'
import json, sys
t = open(sys.argv[1]).read()
try: g = json.loads(t)
except Exception: print("not JSON:", t[:300].replace("\n", " ")); sys.exit()
if "error" in g: print("error:", str(g["error"])[:300]); sys.exit()
n = (g.get("elements") or {}).get("nodes") or []; e = (g.get("elements") or {}).get("edges") or []
names = sorted({(x["data"].get("app") or x["data"].get("service") or "?") + ("/" + x["data"]["version"] if x["data"].get("version") else "") for x in n})
print(f"{len(n)} nodes, {len(e)} edges: {' '.join(names)}")
PY
}
echo "[ours] Kiali status (external services):"; curl -s -m 10 "$K/api/status" | head -c 1500; echo
echo "[ours] the Graph for namespace default after step 17:"; G1=$(graph after-tip); echo "$G1"
note 18 'select Graph, Namespace default' - 'an overview of your mesh with the relationships between the Bookinfo services' "$G1"

echo; echo "## [ours] cross-check A: the same 100 requests through the page's own address, localhost:8080"
for i in $(seq 1 100); do curl -s -o /dev/null "http://localhost:8080/productpage"; done; sleep 20
G2=$(graph localhost); echo "$G2"
note A '[ours] 100 requests to localhost:8080, then Graph again' - '(not in the guide)' "$G2"
echo; echo "## [ours] cross-check B: add the Prometheus addon from the same folder, send 100 more, Graph again"
kubectl apply -f samples/addons/prometheus.yaml; kubectl rollout status deployment/prometheus -n istio-system --timeout=300s
sleep 20; for i in $(seq 1 100); do curl -s -o /dev/null "http://localhost:8080/productpage"; done; sleep 45
G3=$(graph with-prometheus); echo "$G3"
note B '[ours] kubectl apply -f samples/addons/prometheus.yaml; 100 requests; Graph again' - '(not in the guide)' "$G3"
kill $DB $PF 2>/dev/null

# ---------- Uninstall
echo; echo "[ours] Bookinfo cleanup, as the page links to (Bookinfo page, Cleanup): samples/bookinfo/platform/kube/cleanup.sh; stdin from /dev/null is ours"
run U0 'samples/bookinfo/platform/kube/cleanup.sh < /dev/null'
note U0 'samples/bookinfo/platform/kube/cleanup.sh' $RC 'deletes Bookinfo and its configuration' "exit $RC"
run U1 'kubectl delete -f samples/addons' 2>&1 | tee "$OUT/delete-addons.txt"
note U1 'kubectl delete -f samples/addons' "$(grep -o '^\[exit [0-9]*' "$OUT/delete-addons.txt" | tr -dc 0-9)" '(no output shown)' "$(grep -c 'deleted' "$OUT/delete-addons.txt") deleted, $(grep -c 'NotFound\|not found' "$OUT/delete-addons.txt") not found"
run U2 'istioctl uninstall -y --purge' 2>&1 | tee "$OUT/uninstall.txt"
note U2 'istioctl uninstall -y --purge' "$(grep -o '^\[exit [0-9]*' "$OUT/uninstall.txt" | tr -dc 0-9)" 'deletes Istio; errors for missing resources are safe to ignore' "$(tail -3 "$OUT/uninstall.txt" | one)"
run U3 'kubectl delete namespace istio-system'
note U3 'kubectl delete namespace istio-system' $RC 'removes the namespace' "exit $RC"
run U4 'kubectl label namespace default istio-injection-'
note U4 'kubectl label namespace default istio-injection-' $RC 'removes the label' "exit $RC"
run U5 'kubectl kustomize "github.com/kubernetes-sigs/gateway-api/config/crd?ref=v1.7.0" | kubectl delete -f -'
note U5 'delete Gateway API CRDs v1.7.0' $RC 'removes the CRDs' "exit $RC; left: $(kubectl get crd -o name | grep -c 'gateway.networking.k8s.io')"
echo "[ours] anything left:"; kubectl get all -A --no-headers 2>/dev/null | grep -vE 'kube-system|local-path-storage|service/kubernetes' || echo "nothing beyond the cluster's own"
kubectl get crd -o name | grep -i istio || echo "no Istio CRDs"
kubectl get mutatingwebhookconfiguration,validatingwebhookconfiguration -o name | grep -i istio || echo "no Istio webhooks"

cd "$HERE"; kind delete cluster
echo; echo "===== steps"; column -t -s $'\t' "$OUT/steps.tsv" | cut -c1-400
echo "run finished $(date -u +%FT%TZ)"
