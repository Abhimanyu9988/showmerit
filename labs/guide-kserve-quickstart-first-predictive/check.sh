#!/usr/bin/env bash
# Follows KServe's "Quickstart Guide" (https://kserve.github.io/website/docs/getting-started/quickstart-guide), the
# "Local Cluster (Kind/Minikube)" tab with kind, then "KServe Only" > "Using Quick Install Script" > Standard mode,
# then "Deploy Your First Predictive Model with InferenceService"
# (https://kserve.github.io/website/docs/getting-started/predictive-first-isvc), word for word, on a plain GitHub
# runner (Ubuntu, 4 CPUs, no GPU).
# Source read: guide-as-read/*.md, from kserve/website main e4cf273 (21 Dec 2026), read 24 Dec 2026. The live /docs/
# pages are the 0.21 copies (versioned_docs/version-0.21), byte for byte the same blobs: quickstart-guide efc6db2,
# predictive-first-isvc dc25b09, genai-first-isvc 5325ded.
# Anything marked [ours] is not in the guide. Not run: Minikube, Knative mode, kserve-install.sh routes, the other
# install tabs, "Deploy Your First LLM" (its InferenceService asks for nvidia.com/gpu: 1; this runner has no GPU),
# the Real DNS tab (needs your own domain), Magic DNS (xip.io), the Python client tab.
# No cloud account, no secrets, no sign-up.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
Q=guide-as-read/quickstart-guide.md; P=guide-as-read/predictive-first-isvc.md
for c in 'kind create cluster' 'git clone https://github.com/kserve/kserve.git' \
  'curl -sL "https://github.com/kserve/kserve/releases/download/v0.21.0/kserve-standard-mode-full-install-with-manifests.sh" | bash'; do
  grep -qF -- "$c" "$Q" || { echo "LAB INCOMPLETE: the quickstart no longer has: $c"; exit 1; }; done
for c in 'kubectl create namespace kserve-test' 'storageUri: "gs://kfserving-examples/models/sklearn/1.0/model"' \
  'kubectl get inferenceservices sklearn-iris -n kserve-test' 'kubectl get svc istio-ingressgateway -n istio-system' \
  'kubectl port-forward --namespace istio-system svc/${INGRESS_GATEWAY_SERVICE} 8080:80' \
  'curl -v -H "Content-Type: application/json" http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict -d @./iris-input.json' \
  'docs/samples/v1beta1/sklearn/v1/perf.yaml -n kserve-test'; do
  grep -qF -- "$c" "$P" || { echo "LAB INCOMPLETE: the predictive tutorial no longer has: $c"; exit 1; }; done

note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-${1:-300}; }
now() { date +%s; }
# [ours] run curl from a throwaway pod inside the cluster (the tab says "If you are calling from in cluster")
incluster() { # name url
  kubectl delete pod "$1" -n default --ignore-not-found --wait=true >/dev/null 2>&1
  kubectl run "$1" -n default --image=curlimages/curl:8.11.1 --restart=Never --command -- \
    curl -sS -v -m 20 -H "Content-Type: application/json" "$2" \
    -d '{"instances": [[6.8,  2.8,  4.8,  1.4], [6.0,  3.4,  4.5,  1.6]]}' >/dev/null 2>&1
  for i in $(seq 1 90); do ph=$(kubectl get pod "$1" -n default -o jsonpath='{.status.phase}' 2>/dev/null)
    case "$ph" in Succeeded|Failed) break;; esac; sleep 2; done
  kubectl logs "$1" -n default > "$OUT/$1.txt" 2>&1
  CODE=$(kubectl get pod "$1" -n default -o jsonpath='{.status.containerStatuses[0].state.terminated.exitCode}' 2>/dev/null)
  echo "pod phase ${ph:-none}, curl exit ${CODE:-none}"; cat "$OUT/$1.txt"
}

echo "## the machine"; uname -a; . /etc/os-release; echo "$PRETTY_NAME"; nproc; free -g | head -2; df -h / | tail -1
{ echo "os: $PRETTY_NAME"; echo "arch: $(uname -m)"; echo "cpus: $(nproc)"; echo "memory: $(free -g | awk '/Mem/{print $2}') GB"
  echo "docker: $(docker version --format '{{.Server.Version}}' 2>&1)"; echo "kind: $(kind version 2>&1)"; } > "$OUT/versions.txt"

echo; echo "######## Q1: Verify Installations (kubectl, helm, git)"
for c in 'kubectl version --client' 'helm version' 'git --version'; do
  echo "\$ $c"; $c > /tmp/v.txt 2>&1; RC=$?; cat /tmp/v.txt; echo "$c: $(one 200 < /tmp/v.txt)" >> "$OUT/versions.txt"
  note Q1 "$c" $RC 'prints the version' "exit $RC: $(one 200 < /tmp/v.txt)"
done

echo; echo "######## Q2: kind create cluster"
T=$(now); kind create cluster > /tmp/kind.txt 2>&1; RC=$?; cat /tmp/kind.txt
SV=$(kubectl version -o json 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin)["serverVersion"]; print(d["gitVersion"])' 2>&1)
echo "kubernetes server: $SV" >> "$OUT/versions.txt"
note Q2 'kind create cluster' $RC 'a local Kubernetes cluster (1.32 or higher is required)' "exit $RC in $(( $(now)-T )) s; server $SV"

echo; echo "######## Q3: git clone https://github.com/kserve/kserve.git; cd kserve"
WORK=$(mktemp -d); cd "$WORK"   # [ours] a scratch folder to clone into
T=$(now); git clone https://github.com/kserve/kserve.git > /tmp/clone.txt 2>&1; RC=$?; tail -3 /tmp/clone.txt; cd kserve
note Q3 'git clone https://github.com/kserve/kserve.git && cd kserve' $RC 'First, clone the KServe repository' "exit $RC in $(( $(now)-T )) s; HEAD $(git log -1 --format='%h %ad' --date=short 2>&1)"

echo; echo "######## Q4: KServe Only > Using Quick Install Script > Standard mode"
echo '$ curl -sL "https://github.com/kserve/kserve/releases/download/v0.21.0/kserve-standard-mode-full-install-with-manifests.sh" | bash'
T=$(now)
curl -sL "https://github.com/kserve/kserve/releases/download/v0.21.0/kserve-standard-mode-full-install-with-manifests.sh" | bash > "$OUT/install.txt" 2>&1
RC=${PIPESTATUS[1]}; tail -40 "$OUT/install.txt"
kubectl get ns > "$OUT/namespaces.txt" 2>&1; cat "$OUT/namespaces.txt"
kubectl get pods -A -o wide > "$OUT/pods-after-install.txt" 2>&1; cat "$OUT/pods-after-install.txt"
kubectl get ingressclass,gatewayclass 2>&1 | tee "$OUT/ingress-classes.txt"
kubectl get cm inferenceservice-config -n kserve -o jsonpath='{.data.ingress}' > "$OUT/isvc-config-ingress.txt" 2>&1
kubectl get cm inferenceservice-config -n kserve -o jsonpath='{.data.deploy}' > "$OUT/isvc-config-deploy.txt" 2>&1
cat "$OUT/isvc-config-ingress.txt" "$OUT/isvc-config-deploy.txt"; echo
echo "kserve controller image: $(kubectl get deploy -n kserve -o jsonpath='{range .items[*]}{.spec.template.spec.containers[*].image}{" "}{end}' 2>&1)" >> "$OUT/versions.txt"
echo "cert-manager image: $(kubectl get deploy -n cert-manager -o jsonpath='{.items[0].spec.template.spec.containers[0].image}' 2>&1)" >> "$OUT/versions.txt"
NS=$(awk 'NR>1{print $1}' "$OUT/namespaces.txt" | tr '\n' ' ')
note Q4 'curl -sL ".../v0.21.0/kserve-standard-mode-full-install-with-manifests.sh" | bash' $RC 'a fully functional KServe environment ready for experimentation' "bash exit $RC in $(( $(now)-T )) s; last line: $(grep -av '^=*$' "$OUT/install.txt" | tail -1 | one 120); namespaces: $NS; ingress/gateway classes: $(awk 'NR>1{print $1}' "$OUT/ingress-classes.txt" | one 120)"

echo; echo "######## P1: kubectl create namespace kserve-test"
kubectl create namespace kserve-test > /tmp/p1.txt 2>&1; RC=$?; cat /tmp/p1.txt
note P1 'kubectl create namespace kserve-test' $RC 'a namespace for KServe resources' "exit $RC: $(one 150 < /tmp/p1.txt)"

echo; echo "######## P2: Create an InferenceService (Apply from stdin)"
kubectl apply -n kserve-test -f - > /tmp/p2.txt 2>&1 <<EOF
apiVersion: "serving.kserve.io/v1beta1"
kind: "InferenceService"
metadata:
  name: "sklearn-iris"
  namespace: kserve-test
spec:
  predictor:
    model:
      modelFormat:
        name: sklearn
      storageUri: "gs://kfserving-examples/models/sklearn/1.0/model"
      resources:
        requests:
          cpu: "100m"
          memory: "512Mi"
        limits:
          cpu: "1"
          memory: "1Gi"
EOF
RC=$?; cat /tmp/p2.txt
note P2 'kubectl apply -n kserve-test -f - <<EOF (sklearn-iris InferenceService)' $RC 'the InferenceService is created' "exit $RC: $(one 150 < /tmp/p2.txt)"

echo; echo "######## P3: Check InferenceService status"
kubectl get inferenceservices sklearn-iris -n kserve-test > /tmp/p3a.txt 2>&1; RC=$?; cat /tmp/p3a.txt
FIRST=$(one 300 < /tmp/p3a.txt)
echo "[ours] the page has no wait; we wait up to 10 min for Ready, then ask again"
T=$(now); kubectl wait --for=condition=Ready inferenceservice/sklearn-iris -n kserve-test --timeout=600s 2>&1; WRC=$?
kubectl get inferenceservices sklearn-iris -n kserve-test > "$OUT/isvc-get.txt" 2>&1; RC=$?; cat "$OUT/isvc-get.txt"
kubectl get inferenceservice sklearn-iris -n kserve-test -o yaml > "$OUT/isvc.yaml" 2>&1
kubectl get pods,svc,ingress,deploy -n kserve-test -o wide > "$OUT/kserve-test-objects.txt" 2>&1; cat "$OUT/kserve-test-objects.txt"
kubectl get httproute -n kserve-test >> "$OUT/kserve-test-objects.txt" 2>&1
kubectl describe ingress -n kserve-test > "$OUT/ingress-describe.txt" 2>&1; cat "$OUT/ingress-describe.txt"
URL=$(kubectl get inferenceservice sklearn-iris -n kserve-test -o jsonpath='{.status.url}' 2>/dev/null)
echo "sklearn runtime image: $(kubectl get pods -n kserve-test -o jsonpath='{.items[0].spec.containers[0].image}' 2>&1)" >> "$OUT/versions.txt"
note P3 'kubectl get inferenceservices sklearn-iris -n kserve-test' $RC 'READY True, URL http://sklearn-iris.kserve-test.example.com' "at once: $FIRST | [ours] wait for Ready: exit $WRC after $(( $(now)-T )) s | then: $(tail -n +2 "$OUT/isvc-get.txt" | one 250) | status.url: ${URL:-none}"

echo; echo "######## P4: Determine the ingress IP and ports"
kubectl get svc istio-ingressgateway -n istio-system > /tmp/p4.txt 2>&1; RC=$?; cat /tmp/p4.txt
note P4 'kubectl get svc istio-ingressgateway -n istio-system' $RC 'lists the istio-ingressgateway Service (TYPE LoadBalancer)' "exit $RC: $(one 200 < /tmp/p4.txt)"
echo '--- Load Balancer tab'
export INGRESS_HOST=$(kubectl -n istio-system get service istio-ingressgateway -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/tmp/p4b.txt)
export INGRESS_PORT=$(kubectl -n istio-system get service istio-ingressgateway -o jsonpath='{.spec.ports[?(@.name=="http2")].port}' 2>>/tmp/p4b.txt)
cat /tmp/p4b.txt
note P4 'export INGRESS_HOST=... INGRESS_PORT=... (Load Balancer tab)' 0 'the gateway address and port' "INGRESS_HOST='$INGRESS_HOST' INGRESS_PORT='$INGRESS_PORT'; $(one 200 < /tmp/p4b.txt)"
echo '--- Port Forward tab'
INGRESS_GATEWAY_SERVICE=$(kubectl get svc --namespace istio-system --selector="app=istio-ingressgateway" --output jsonpath='{.items[0].metadata.name}' 2>/tmp/p4c.txt)
cat /tmp/p4c.txt
kubectl port-forward --namespace istio-system svc/${INGRESS_GATEWAY_SERVICE} 8080:80 > /tmp/pf.txt 2>&1 &   # [ours] & instead of a second terminal
PF=$!; sleep 8   # [ours]
PFUP=$(kill -0 $PF 2>/dev/null && echo running || echo exited); cat /tmp/pf.txt
note P4 'kubectl port-forward --namespace istio-system svc/${INGRESS_GATEWAY_SERVICE} 8080:80' 0 'forwards localhost:8080 to the ingress gateway' "INGRESS_GATEWAY_SERVICE='$INGRESS_GATEWAY_SERVICE' ($(one 120 < /tmp/p4c.txt)); port-forward $PFUP: $(one 200 < /tmp/pf.txt)"

echo; echo "######## P5: Perform inference"
cat <<EOF > "./iris-input.json"
{
  "instances": [
    [6.8,  2.8,  4.8,  1.4],
    [6.0,  3.4,  4.5,  1.6]
  ]
}
EOF
echo '--- From Ingress gateway with HOST Header tab'
export INGRESS_HOST=localhost
export INGRESS_PORT=8080
SERVICE_HOSTNAME=$(kubectl get inferenceservice sklearn-iris -n kserve-test -o jsonpath='{.status.url}' | cut -d "/" -f 3)
curl -v -m 30 -H "Host: ${SERVICE_HOSTNAME}" -H "Content-Type: application/json" "http://${INGRESS_HOST}:${INGRESS_PORT}/v1/models/sklearn-iris:predict" -d @./iris-input.json > "$OUT/curl-host-header.txt" 2>&1   # [ours] -m 30
RC=$?; cat "$OUT/curl-host-header.txt"
note P5 'curl -v -H "Host: ${SERVICE_HOSTNAME}" ... http://localhost:8080/v1/models/sklearn-iris:predict' $RC '{"predictions": [1, 1]}' "exit $RC, SERVICE_HOSTNAME='$SERVICE_HOSTNAME': $(grep -aE '^< HTTP|predictions|Failed|refused|error' "$OUT/curl-host-header.txt" | one 200)"
echo '--- From local cluster gateway tab (from a pod in the cluster [ours])'
incluster curl-ours-local-gw "http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict"
note P5 'curl -v -H "Content-Type: application/json" http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict -d @./iris-input.json (in cluster)' "${CODE:-x}" '{"predictions": [1, 1]}' "$(grep -aE '^< HTTP|predictions|Could not resolve|refused|timed out' "$OUT/curl-ours-local-gw.txt" | one 200)"

echo; echo "######## [ours] is the model itself up? Same request straight to the predictor Service (not in the guide)"
PSVC=$(kubectl get svc -n kserve-test -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | grep -m1 predictor)
echo "predictor service: ${PSVC:-none}"
incluster curl-ours-predictor "http://${PSVC:-sklearn-iris-predictor}.kserve-test/v1/models/sklearn-iris:predict"
note ours "curl http://${PSVC:-none}.kserve-test/v1/models/sklearn-iris:predict (in cluster) [ours]" "${CODE:-x}" '(not in the guide) shows whether the model answers' "$(grep -aE '^< HTTP|predictions|Could not resolve|refused' "$OUT/curl-ours-predictor.txt" | one 200)"

echo; echo "######## P6: Run performance test (optional)"
kubectl create -f https://raw.githubusercontent.com/kserve/kserve/release-0.21/docs/samples/v1beta1/sklearn/v1/perf.yaml -n kserve-test > /tmp/p6.txt 2>&1; RC=$?; cat /tmp/p6.txt
JOB_NAME=$(kubectl get jobs -n kserve-test -o jsonpath='{.items[0].metadata.name}')
echo "[ours] the page shows the result after the 1-minute test; we wait up to 6 min for the Job to finish"
kubectl wait --for=condition=complete job/$JOB_NAME -n kserve-test --timeout=360s 2>&1; WRC=$?
kubectl logs job/$JOB_NAME -n kserve-test > "$OUT/perf-logs.txt" 2>&1; cat "$OUT/perf-logs.txt"
kubectl get job,pods -n kserve-test -o wide 2>&1 | tee -a "$OUT/kserve-test-objects.txt"
note P6 'kubectl create -f .../release-0.21/docs/samples/v1beta1/sklearn/v1/perf.yaml -n kserve-test; kubectl logs job/$JOB_NAME' $RC 'vegeta report: Success 100.00%, Status Codes 200:30000' "create exit $RC; job $JOB_NAME complete-wait exit $WRC; $(grep -aE 'Requests|Success|Status Codes|Error Set' -A1 "$OUT/perf-logs.txt" | one 300)"

kill $PF 2>/dev/null
echo; echo "######## [ours] clean up the throwaway cluster"
kind delete cluster 2>&1 | tail -2
echo; echo "## summary"; column -t -s $'\t' "$OUT/steps.tsv" | cut -c1-500
cat "$OUT/versions.txt"
