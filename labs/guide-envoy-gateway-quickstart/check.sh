#!/usr/bin/env bash
# Follows Envoy Gateway's v1.10 "Quickstart" word for word on a throwaway kind cluster.
# Guide: https://gateway.envoyproxy.io/v1.10/tasks/quickstart/ (source read: guide-as-read.md)
# The page's two version shortcodes both render v1.10.1 (site/layouts/shortcodes/{helm,yaml}-version.html).
# Anything marked [ours] is not in the guide. Needs Docker, kind, kubectl, helm, jq. No cloud account, no secrets.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
# [ours] newest kind release, as a reader following the kind install page today would get
mkdir -p bin; KIND_VERSION=${KIND_VERSION:-$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/kubernetes-sigs/kind/releases/latest | sed 's|.*/||')}
curl -fsSL -o bin/kind "https://github.com/kubernetes-sigs/kind/releases/download/$KIND_VERSION/kind-linux-amd64" && chmod +x bin/kind && export PATH="$PWD/bin:$PATH"
[ -f rerun.env ] && . ./rerun.env
if [ -n "${HELM3:-}" ]; then curl -fsSL "https://get.helm.sh/helm-$HELM3-linux-amd64.tar.gz" | tar xz -C bin --strip-components=1 linux-amd64/helm || { echo "LAB INCOMPLETE: no helm $HELM3"; exit 1; }; fi
for t in docker kind kubectl helm jq; do command -v $t >/dev/null || { echo "missing: $t"; exit 1; }; done

run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
crds() { kubectl get crd -o name 2>/dev/null | grep -E 'gateway\.(networking\.k8s|envoyproxy)\.io|networking\.x-k8s\.io' | sort; }
# one line per CRD: name, Gateway API bundle version, hash of its schema as the cluster stores it
crdstate() { kubectl get crd -o json | jq -c '.items[] | select(.metadata.name|test("gateway\\.(networking\\.k8s|envoyproxy)\\.io$|networking\\.x-k8s\\.io$")) | {n:.metadata.name, b:(.metadata.annotations["gateway.networking.k8s.io/bundle-version"]//"-"), s:.spec.versions}' | while read -r l; do echo "$(jq -r '.n+" "+.b' <<<"$l") $(jq -cS .s <<<"$l" | sha256sum | cut -c1-12)"; done | sort; }
left() { echo "--- $1"; echo "CRDs: $(crds | wc -l)"; kubectl get ns envoy-gateway-system --no-headers 2>&1; kubectl get all,secret,cm,sa -n envoy-gateway-system 2>&1 | grep -v kube-root-ca; kubectl get validatingadmissionpolicy,validatingadmissionpolicybinding,mutatingwebhookconfiguration,clusterrole,clusterrolebinding -o name 2>/dev/null | grep -iE 'gateway|envoy|eg-'; }

echo "guide: https://gateway.envoyproxy.io/v1.10/tasks/quickstart/"; echo "read: 2026-12-17, envoyproxy/gateway main, file blob $(git hash-object guide-as-read.md)"
echo "run started $(date -u +%FT%TZ)"
{ kind version; helm version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; uname -m; } 2>&1 | tee "$OUT/versions.txt"

run 0 'kind create cluster'   # the guide's prerequisite: "A Kubernetes cluster."
[ $RC = 0 ] || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
echo '[ours] wait for the node'; kubectl wait --for=condition=Ready node --all --timeout=180s
until kubectl get sa default >/dev/null 2>&1; do sleep 1; done
kubectl version | tee -a "$OUT/versions.txt"
echo "CRDs before the guide: $(crds | wc -l)"

run 1 'helm install eg oci://docker.io/envoyproxy/gateway-helm --version v1.10.1 -n envoy-gateway-system --create-namespace'
[ $RC = 0 ] || { echo "LAB INCOMPLETE: chart did not install"; exit 1; }
crdstate > "$OUT/crds-fresh-1.10.1.txt"; cat "$OUT/crds-fresh-1.10.1.txt"
note 1 'helm install' $RC 'Install the Gateway API CRDs and Envoy Gateway' "$(helm ls -n envoy-gateway-system --no-headers 2>/dev/null | tr -s ' \t' ' '); CRDs: $(crds | wc -l)"

run 2 'kubectl wait --timeout=5m -n envoy-gateway-system deployment/envoy-gateway --for=condition=Available'
note 2 'kubectl wait' $RC 'Envoy Gateway becomes available' "exit $RC"

run 3 'kubectl apply -f https://github.com/envoyproxy/gateway/releases/download/v1.10.1/quickstart.yaml -n default'
note 3 'kubectl apply quickstart.yaml' $RC 'GatewayClass, Gateway, HTTPRoute and example app installed' "exit $RC"

# Tab "Without LoadBalancer Support": kind has no load balancer
GETSVC='export ENVOY_SERVICE=$(kubectl get svc -n envoy-gateway-system --selector=gateway.envoyproxy.io/owning-gateway-namespace=default,gateway.envoyproxy.io/owning-gateway-name=eg -o jsonpath='"'{.items[0].metadata.name}'"')'
run 4 "$GETSVC"; echo "ENVOY_SERVICE right after step 3: '${ENVOY_SERVICE:-}'"
echo '[ours] wait for the backend and the proxy pod, then ask again if it was empty'
kubectl rollout status deploy/backend -n default --timeout=300s
for i in $(seq 1 60); do kubectl get deploy -n envoy-gateway-system -l gateway.envoyproxy.io/owning-gateway-name=eg -o name | grep -q . && break; sleep 2; done
kubectl wait -n envoy-gateway-system deploy -l gateway.envoyproxy.io/owning-gateway-name=eg --for=condition=Available --timeout=300s
[ -n "${ENVOY_SERVICE:-}" ] || run 4-again "$GETSVC"
note 4 'get the Envoy service name' $RC 'the name of the Envoy service' "$ENVOY_SERVICE"
kubectl get svc,pods -n envoy-gateway-system; kubectl get gateway eg -o json | jq -c '.status.conditions[]|{type,status,reason,message}'

run 5 'kubectl -n envoy-gateway-system port-forward service/${ENVOY_SERVICE} 8888:80 &'; PF=$!
sleep 5 # [ours] let the port-forward start
run 6 'curl --verbose --header "Host: www.example.com" http://localhost:8888/get'
CODE=$(curl -s -o "$OUT/curl-portforward.json" -w '%{http_code}' --header "Host: www.example.com" http://localhost:8888/get)
note 6 'curl through the port-forward' $RC 'the example app answers through Envoy proxy' "HTTP $CODE, pod $(jq -r .pod "$OUT/curl-portforward.json" 2>/dev/null)"
kill $PF 2>/dev/null

if [ -z "${NO_METALLB:-}" ]; then
echo; echo '## [ours] MetalLB, which the guide recommends when there is no load balancer, then the tab "With External LoadBalancer Support"'
MLB=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/metallb/metallb/releases/latest | sed 's|.*/||'); echo "MetalLB $MLB" | tee -a "$OUT/versions.txt"
kubectl apply -f "https://raw.githubusercontent.com/metallb/metallb/$MLB/config/manifests/metallb-native.yaml" >/dev/null; echo "[exit $?]"
kubectl wait -n metallb-system deploy/controller --for=condition=Available --timeout=240s; kubectl rollout status -n metallb-system ds/speaker --timeout=240s
NET=$(docker network inspect kind | jq -r '.[0].IPAM.Config[].Subnet' | grep -v : | head -1 | cut -d. -f1-2)
for i in $(seq 1 20); do kubectl apply -f - <<Y && break
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata: {name: pool, namespace: metallb-system}
spec: {addresses: ["$NET.255.200-$NET.255.220"]}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata: {name: l2, namespace: metallb-system}
Y
sleep 3; done
kubectl wait gateway/eg --for=condition=Programmed --timeout=120s; sleep 5
run 7 "export GATEWAY_HOST=\$(kubectl get gateway/eg -o jsonpath='{.status.addresses[0].value}')"; echo "GATEWAY_HOST=$GATEWAY_HOST"
run 8 'curl --verbose --max-time 20 --header "Host: www.example.com" http://$GATEWAY_HOST/get'   # --max-time is ours
CODE=$(curl -s --max-time 20 -o "$OUT/curl-lb.json" -w '%{http_code}' --header "Host: www.example.com" "http://$GATEWAY_HOST/get")
note 8 'curl through the external IP' $RC 'the example app answers through Envoy proxy' "HTTP $CODE at $GATEWAY_HOST"

fi

echo; left 'before clean-up' | tee "$OUT/before-cleanup.txt"
run 9 'kubectl delete -f https://github.com/envoyproxy/gateway/releases/download/v1.10.1/quickstart.yaml --ignore-not-found=true'
note 9 'kubectl delete quickstart.yaml' $RC 'GatewayClass, Gateway, HTTPRoute and example app deleted' "left in default: $(kubectl get gatewayclass,gateway,httproute,deploy,sa,svc -n default -o name 2>/dev/null | grep -vE 'service/kubernetes|serviceaccount/default' | tr '\n' ' ')"
run 10 'helm uninstall eg -n envoy-gateway-system'
R10=$RC; sleep 60 # [ours] give deletions a minute
left 'a minute after clean-up' | tee "$OUT/after-cleanup.txt"; crds | tee "$OUT/crds-after-cleanup.txt"
note 10 'helm uninstall' $R10 'Delete the Gateway API CRDs and Envoy Gateway' "CRDs still there: $(crds | wc -l) ($(crds | grep -c networking) Gateway API, $(crds | grep -c envoyproxy) Envoy Gateway); envoy-gateway deployment: $(kubectl get deploy -n envoy-gateway-system --no-headers 2>/dev/null | wc -l)"

echo; echo '## [ours] do the leftovers get in the way? a new pod in default and in envoy-gateway-system, and the webhook that stayed'
kubectl get mutatingwebhookconfiguration -o json | jq -c '.items[].webhooks[]|{name,failurePolicy,service:.clientConfig.service.name,ns:.namespaceSelector}'
for n in default envoy-gateway-system; do kubectl run probe -n $n --image=registry.k8s.io/pause:3.10 --restart=Never; kubectl wait -n $n pod/probe --for=condition=Ready --timeout=60s; kubectl delete pod probe -n $n --wait=false; done
echo 'the same clean-up for the release only, dry look at what Helm itself says about CRDs:'; helm uninstall --help | grep -i crd || echo '(helm uninstall --help does not mention CRDs)'

if [ "$(crds | wc -l)" != 0 ]; then
  echo; echo '## [ours] way past it: delete the CRDs the chart itself ships'
  echo '$ helm show crds oci://docker.io/envoyproxy/gateway-helm --version v1.10.1 | kubectl delete --ignore-not-found -f -'
  helm show crds oci://docker.io/envoyproxy/gateway-helm --version v1.10.1 | kubectl delete --ignore-not-found -f -; echo "[exit $?]"
  note W1 'helm show crds | kubectl delete' - '(not in the guide)' "CRDs left: $(crds | wc -l)"

  echo; echo '## [ours] does it matter? install the previous release, clean up as the guide says, then install v1.10.1'
  kubectl get ns envoy-gateway-system >/dev/null 2>&1 && kubectl delete ns envoy-gateway-system
  helm install eg oci://docker.io/envoyproxy/gateway-helm --version v1.9.5 -n envoy-gateway-system --create-namespace >/dev/null; echo "[exit $?]"
  crdstate > "$OUT/crds-fresh-1.9.5.txt"
  helm uninstall eg -n envoy-gateway-system; sleep 10
  run W2 'helm install eg oci://docker.io/envoyproxy/gateway-helm --version v1.10.1 -n envoy-gateway-system --create-namespace'
  crdstate > "$OUT/crds-1.10.1-after-1.9.5-cleanup.txt"
  echo "same as a fresh v1.10.1?"; diff "$OUT/crds-fresh-1.10.1.txt" "$OUT/crds-1.10.1-after-1.9.5-cleanup.txt" && echo identical
  echo "same as v1.9.5?"; diff "$OUT/crds-fresh-1.9.5.txt" "$OUT/crds-1.10.1-after-1.9.5-cleanup.txt" && echo identical
  note W2 'v1.9.5, guide clean-up, v1.10.1' $RC '(not in the guide)' "CRDs that differ from a fresh v1.10.1: $(diff "$OUT/crds-fresh-1.10.1.txt" "$OUT/crds-1.10.1-after-1.9.5-cleanup.txt" | grep -c '^<'); that differ from v1.9.5: $(diff "$OUT/crds-fresh-1.9.5.txt" "$OUT/crds-1.10.1-after-1.9.5-cleanup.txt" | grep -c '^<')"
  kubectl wait --timeout=3m -n envoy-gateway-system deployment/envoy-gateway --for=condition=Available
  kubectl logs -n envoy-gateway-system deploy/envoy-gateway 2>&1 | grep -iE 'crd|error|no match' | head -10
fi
echo; echo '## summary'; cat "$OUT/steps.tsv"
echo "LAB COMPLETE $(date -u +%FT%TZ)"
[ "${KEEP:-0}" = 1 ] || kind delete cluster
