#!/usr/bin/env bash
# Rerun for labs/guide-kserve-quickstart-first-predictive (24 Dec 2026). That run: after the Quickstart's Standard-mode
# quick install, the predictive tutorial's ingress steps fail (no istio-system), none of its curl routes reach the
# model, and its load test gets 0% success; the model itself answers on the sklearn-iris-predictor Service.
# Here, with that cause removed, two ways:
#  A) Standard mode again, then a workaround [ours]: port-forward the predictor Service and send the page's request.
#  B) The same tab's other command, Knative mode (it installs Istio and Knative), then the tutorial as written.
# Guide text: ../guide-kserve-quickstart-first-predictive/guide-as-read/ (kserve/website main e4cf273, read 24 Dec 2026).
# The perf.yaml URL: the live page shows "release-<ActiveDocsVersion />" literally inside the command (kserve/website
# PR 824, open, changes it to release-0.21); we use release-0.21 [ours], and also run the literal text once.
# No cloud account, no secrets, no sign-up. Anything marked [ours] is not in the guide.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'part\tstep\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
PART=A
note() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$PART" "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-${1:-300}; }
now() { date +%s; }
incluster() { # [ours] name url: curl from a throwaway pod inside the cluster
  kubectl delete pod "$1" -n default --ignore-not-found --wait=true >/dev/null 2>&1
  kubectl run "$1" -n default --image=curlimages/curl:8.11.1 --restart=Never --command -- \
    curl -sS -v -m 20 -H "Content-Type: application/json" "$2" \
    -d '{"instances": [[6.8,  2.8,  4.8,  1.4], [6.0,  3.4,  4.5,  1.6]]}' >/dev/null 2>&1
  for i in $(seq 1 90); do ph=$(kubectl get pod "$1" -n default -o jsonpath='{.status.phase}' 2>/dev/null)
    case "$ph" in Succeeded|Failed) break;; esac; sleep 2; done
  kubectl logs "$1" -n default > "$OUT/$PART-$1.txt" 2>&1
  CODE=$(kubectl get pod "$1" -n default -o jsonpath='{.status.containerStatuses[0].state.terminated.exitCode}' 2>/dev/null)
  echo "pod phase ${ph:-none}, curl exit ${CODE:-none}"; cat "$OUT/$PART-$1.txt"
}
deploy_isvc() {
  kubectl create namespace kserve-test 2>&1
  kubectl apply -n kserve-test -f - 2>&1 <<EOF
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
  T=$(now); kubectl wait --for=condition=Ready inferenceservice/sklearn-iris -n kserve-test --timeout=600s 2>&1; WRC=$?   # [ours] wait
  kubectl get inferenceservices sklearn-iris -n kserve-test 2>&1 | tee "$OUT/$PART-isvc-get.txt"
  kubectl get pods,svc,ingress -n kserve-test -o wide 2>&1 | tee "$OUT/$PART-objects.txt"
  note P3 'kubectl get inferenceservices sklearn-iris -n kserve-test' $WRC 'READY True' "[ours] wait exit $WRC after $(( $(now)-T )) s: $(tail -n +2 "$OUT/$PART-isvc-get.txt" | one 200)"
}
iris() { cat <<EOF > "./iris-input.json"
{
  "instances": [
    [6.8,  2.8,  4.8,  1.4],
    [6.0,  3.4,  4.5,  1.6]
  ]
}
EOF
}
perf() {
  kubectl create -f https://raw.githubusercontent.com/kserve/kserve/release-0.21/docs/samples/v1beta1/sklearn/v1/perf.yaml -n kserve-test > /tmp/p6.txt 2>&1; RC=$?; cat /tmp/p6.txt
  JOB_NAME=$(kubectl get jobs -n kserve-test -o jsonpath='{.items[0].metadata.name}')
  kubectl wait --for=condition=complete job/$JOB_NAME -n kserve-test --timeout=360s 2>&1; WRC=$?   # [ours] wait
  kubectl logs job/$JOB_NAME -n kserve-test > "$OUT/$PART-perf-logs.txt" 2>&1; cat "$OUT/$PART-perf-logs.txt"
  note P6 'kubectl create -f .../release-0.21/.../perf.yaml -n kserve-test; kubectl logs job/$JOB_NAME' $RC 'Success 100.00%, Status Codes 200:30000' "job wait exit $WRC; $(grep -aE 'Requests|Success|Status Codes|Error Set' -A1 "$OUT/$PART-perf-logs.txt" | one 300)"
}

echo "## the machine"; . /etc/os-release; echo "$PRETTY_NAME, $(nproc) CPUs, $(free -g | awk '/Mem/{print $2}') GB"
{ echo "os: $PRETTY_NAME"; echo "kind: $(kind version 2>&1)"; echo "kubectl: $(kubectl version --client 2>&1 | head -1)"; echo "helm on PATH: $(helm version --short 2>&1)"; } > "$OUT/versions.txt"
WORK=$(mktemp -d); cd "$WORK"; git clone -q https://github.com/kserve/kserve.git && cd kserve; echo "kserve clone: $(git log -1 --format='%h %ad' --date=short)" >> "$OUT/versions.txt"

echo; echo "################ PART A: Standard mode, then the workaround [ours]"
kind create cluster 2>&1 | tail -3
T=$(now); curl -sL "https://github.com/kserve/kserve/releases/download/v0.21.0/kserve-standard-mode-full-install-with-manifests.sh" | bash > "$OUT/A-install.txt" 2>&1; RC=${PIPESTATUS[1]}; tail -3 "$OUT/A-install.txt"
note Q4 'curl -sL ".../kserve-standard-mode-full-install-with-manifests.sh" | bash' $RC 'KServe environment' "exit $RC in $(( $(now)-T )) s; namespaces: $(kubectl get ns -o name | sed 's#namespace/##' | one 200)"
deploy_isvc; iris
kubectl get svc istio-ingressgateway -n istio-system > /tmp/a4.txt 2>&1; RC=$?; cat /tmp/a4.txt
note P4 'kubectl get svc istio-ingressgateway -n istio-system' $RC 'the istio-ingressgateway Service' "exit $RC: $(one 150 < /tmp/a4.txt)"
echo '--- workaround [ours]: port-forward the predictor Service, then the page request without a Host header'
kubectl port-forward -n kserve-test svc/sklearn-iris-predictor 8080:80 > /tmp/pfa.txt 2>&1 & PF=$!; sleep 6
curl -v -m 30 -H "Content-Type: application/json" "http://localhost:8080/v1/models/sklearn-iris:predict" -d @./iris-input.json > "$OUT/A-workaround-curl.txt" 2>&1; RC=$?; cat "$OUT/A-workaround-curl.txt"
note W1 'kubectl port-forward -n kserve-test svc/sklearn-iris-predictor 8080:80; curl ... http://localhost:8080/v1/models/sklearn-iris:predict -d @./iris-input.json [ours]' $RC '{"predictions": [1, 1]}' "$(grep -aE '^< HTTP|predictions|refused' "$OUT/A-workaround-curl.txt" | one 200)"
kill $PF 2>/dev/null
incluster curl-ours-local-gw "http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict"
note P5 'curl http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict (in cluster, as the page)' "${CODE:-x}" '{"predictions": [1, 1]}' "$(grep -aE '^< HTTP|predictions|Could not resolve' "$OUT/A-curl-ours-local-gw.txt" | one 200)"
incluster curl-ours-predictor "http://sklearn-iris-predictor.kserve-test/v1/models/sklearn-iris:predict"
note W2 'curl http://sklearn-iris-predictor.kserve-test/v1/models/sklearn-iris:predict (in cluster) [ours]' "${CODE:-x}" '{"predictions": [1, 1]}' "$(grep -aE '^< HTTP|predictions|Could not resolve' "$OUT/A-curl-ours-predictor.txt" | one 200)"
echo '--- the perf command exactly as the live page shows it (literal <ActiveDocsVersion />)'
bash -c 'kubectl create -f https://raw.githubusercontent.com/kserve/kserve/release-<ActiveDocsVersion />/docs/samples/v1beta1/sklearn/v1/perf.yaml -n kserve-test' > /tmp/lit.txt 2>&1; RC=$?; cat /tmp/lit.txt
note P6lit 'kubectl create -f https://raw.githubusercontent.com/kserve/kserve/release-<ActiveDocsVersion />/docs/samples/v1beta1/sklearn/v1/perf.yaml -n kserve-test (as shown live)' $RC 'creates the load-test Job' "exit $RC: $(one 200 < /tmp/lit.txt)"
perf
kind delete cluster 2>&1 | tail -1

echo; echo "################ PART B: Knative mode (the same tab's other command), then the tutorial as written"
PART=B
kind create cluster 2>&1 | tail -3
T=$(now); curl -sL "https://github.com/kserve/kserve/releases/download/v0.21.0/kserve-knative-mode-full-install-with-manifests.sh" | bash > "$OUT/B-install.txt" 2>&1; RC=${PIPESTATUS[1]}; tail -5 "$OUT/B-install.txt"
kubectl get pods -A > "$OUT/B-pods-after-install.txt" 2>&1
note Q4 'curl -sL ".../kserve-knative-mode-full-install-with-manifests.sh" | bash' $RC 'KServe environment' "exit $RC in $(( $(now)-T )) s; namespaces: $(kubectl get ns -o name | sed 's#namespace/##' | one 250)"
echo "istio/knative images: $(kubectl get deploy -n istio-system -o jsonpath='{.items[*].spec.template.spec.containers[0].image}' 2>&1) $(kubectl get deploy -n knative-serving activator -o jsonpath='{.spec.template.spec.containers[0].image}' 2>&1)" >> "$OUT/versions.txt"
deploy_isvc; iris
kubectl get svc istio-ingressgateway -n istio-system > /tmp/b4.txt 2>&1; RC=$?; cat /tmp/b4.txt
note P4 'kubectl get svc istio-ingressgateway -n istio-system' $RC 'the istio-ingressgateway Service' "exit $RC: $(tail -n +2 /tmp/b4.txt | one 200)"
INGRESS_GATEWAY_SERVICE=$(kubectl get svc --namespace istio-system --selector="app=istio-ingressgateway" --output jsonpath='{.items[0].metadata.name}')
kubectl port-forward --namespace istio-system svc/${INGRESS_GATEWAY_SERVICE} 8080:80 > /tmp/pfb.txt 2>&1 & PF=$!; sleep 8   # [ours] & and wait
note P4 'kubectl port-forward --namespace istio-system svc/${INGRESS_GATEWAY_SERVICE} 8080:80' 0 'forwards localhost:8080' "service '$INGRESS_GATEWAY_SERVICE', port-forward $(kill -0 $PF 2>/dev/null && echo running || echo exited): $(one 150 < /tmp/pfb.txt)"
export INGRESS_HOST=localhost
export INGRESS_PORT=8080
SERVICE_HOSTNAME=$(kubectl get inferenceservice sklearn-iris -n kserve-test -o jsonpath='{.status.url}' | cut -d "/" -f 3)
curl -v -m 30 -H "Host: ${SERVICE_HOSTNAME}" -H "Content-Type: application/json" "http://${INGRESS_HOST}:${INGRESS_PORT}/v1/models/sklearn-iris:predict" -d @./iris-input.json > "$OUT/B-curl-host-header.txt" 2>&1; RC=$?; cat "$OUT/B-curl-host-header.txt"
note P5 'curl -v -H "Host: ${SERVICE_HOSTNAME}" ... http://localhost:8080/v1/models/sklearn-iris:predict' $RC '{"predictions": [1, 1]}' "SERVICE_HOSTNAME='$SERVICE_HOSTNAME': $(grep -aE '^< HTTP|predictions|refused' "$OUT/B-curl-host-header.txt" | one 200)"
kill $PF 2>/dev/null
incluster curl-ours-local-gw "http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict"
note P5 'curl http://sklearn-iris.kserve-test/v1/models/sklearn-iris:predict (in cluster, as the page)' "${CODE:-x}" '{"predictions": [1, 1]}' "$(grep -aE '^< HTTP|predictions|Could not resolve' "$OUT/B-curl-ours-local-gw.txt" | one 200)"
perf
kind delete cluster 2>&1 | tail -1
echo; echo "## summary"; column -t -s $'\t' "$OUT/steps.tsv" | cut -c1-500; cat "$OUT/versions.txt"
