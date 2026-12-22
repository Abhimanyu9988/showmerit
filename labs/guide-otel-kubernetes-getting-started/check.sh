#!/usr/bin/env bash
# Follows OpenTelemetry's "Getting Started" for Kubernetes word for word on a throwaway kind cluster.
# Guide: https://opentelemetry.io/docs/platforms/kubernetes/getting-started/ (copy read: guide-as-read.md)
# The two values files are the guide's own YAML blocks, unchanged. Anything marked [ours] is not in the guide.
# Needs Docker, kind, kubectl, helm, jq. No cloud account, no secrets.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
GUIDE=https://opentelemetry.io/docs/platforms/kubernetes/getting-started/
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
# [ours] newest kind release, as a reader following the kind install page today would get
mkdir -p bin; KIND_VERSION=${KIND_VERSION:-$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/kubernetes-sigs/kind/releases/latest | sed 's|.*/||')}
curl -fsSL -o bin/kind "https://github.com/kubernetes-sigs/kind/releases/download/$KIND_VERSION/kind-linux-amd64" && chmod +x bin/kind && export PATH="$PWD/bin:$PATH"
for t in docker kind kubectl helm jq; do command -v $t >/dev/null || { echo "missing: $t"; exit 1; }; done

run() { # step-number, command : runs it and shows output and exit code
  echo; echo "## step $1"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
pod() { kubectl get pod -l "app.kubernetes.io/instance=$1" --field-selector=status.phase=Running --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1:].metadata.name}'; }
# [ours] the collector's own counters, read through the API server because they listen on the pod IP
counters() { kubectl get --raw "/api/v1/namespaces/default/pods/$(pod "$1"):8888/proxy/metrics" 2>&1 | grep -E '^otelcol_(receiver_accepted|receiver_refused|scraper_(scraped|errored)|exporter_sent)' ; }
sum() { grep -E "^otelcol_$2" "$1" | grep -F "\"$3\"" | awk '{s+=$NF} END{printf "%d", s}'; }

echo "guide: $GUIDE"; echo "read: 2026-12-16, opentelemetry.io main, file blob $(git hash-object guide-as-read.md)"
echo "run started $(date -u +%FT%TZ)"
{ kind version; helm version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; uname -m; } 2>&1 | tee "$OUT/versions.txt"

run 1 'kind create cluster'
note 1 'kind create cluster' $RC 'a new kind cluster' "$(kubectl get nodes --no-headers 2>&1 | tr -s ' ')"
[ $RC = 0 ] || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
echo '[ours] wait for the node and the default service account'
kubectl wait --for=condition=Ready node --all --timeout=180s
until kubectl get sa default >/dev/null 2>&1; do sleep 1; done
kubectl version | tee -a "$OUT/versions.txt"

run 2 'helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts'
note 2 'helm repo add' $RC 'chart repo added' "exit $RC"
helm search repo open-telemetry/opentelemetry-collector | tee -a "$OUT/versions.txt"   # [ours] record the version

run 3 'helm install otel-collector open-telemetry/opentelemetry-collector --values values-daemonset.yaml'
R3=$RC
echo '[ours] wait for the daemonset, then give it 2 minutes to collect'
kubectl rollout status daemonset -l app.kubernetes.io/instance=otel-collector --timeout=300s; RO=$?
note 3 'helm install (daemonset)' $R3 'a daemonset installation of the Collector running in the cluster' "rollout exit $RO; $(kubectl get ds --no-headers | tr -s ' ')"

run 4 'helm install otel-collector-cluster open-telemetry/opentelemetry-collector --values values-deployment.yaml'
R4=$RC
kubectl rollout status deployment -l app.kubernetes.io/instance=otel-collector-cluster --timeout=300s; RO=$?
note 4 'helm install (deployment)' $R4 'a deployment installation of the Collector running in the cluster' "rollout exit $RO; $(kubectl get deploy --no-headers | tr -s ' ')"

echo; echo '## [ours] 2 minutes with nothing added by us, then read the counters'
sleep 120
measure() { # label: save logs and counters
  kubectl logs "$(pod otel-collector)" > "$OUT/daemonset-$1.log" 2>&1
  counters otel-collector > "$OUT/daemonset-$1-counters.txt"; }
measure guide; cat "$OUT/daemonset-guide-counters.txt"
KM=$(sum "$OUT/daemonset-guide-counters.txt" receiver_accepted_metric_points kubelet_stats)
grep -oE '"error": ".*' "$OUT/daemonset-guide.log" | sort | uniq -c | head -5 | tee "$OUT/kubelet-errors.txt"
echo '[ours] which certificate the kubelet serves'
docker exec kind-control-plane sh -c 'openssl x509 -in /var/lib/kubelet/pki/kubelet.crt -noout -issuer -subject -ext subjectAltName' 2>&1 | tee "$OUT/kubelet-cert.txt"

echo; echo '## [ours] a pod that writes one log line a second, and 5 traces sent over OTLP to the collector on the node'
kubectl run talker --image=busybox:1.37 --restart=Never -- sh -c 'while true; do echo "hello from talker"; sleep 1; done'
NODEIP=$(kubectl get node -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
kubectl run tracer --image=ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:latest --restart=Never -- traces --otlp-insecure --otlp-endpoint "$NODEIP:4317" --traces 5
sleep 45
kubectl get pods -A -o wide | tee "$OUT/pods.txt"
kubectl logs tracer --tail=20

measure after-our-pods
kubectl logs "$(pod otel-collector-cluster)" > "$OUT/deployment-guide.log" 2>&1
counters otel-collector-cluster > "$OUT/deployment-guide-counters.txt"
kubectl get cm -o yaml > "$OUT/configmaps.yaml"
D="$OUT/daemonset-after-our-pods-counters.txt"; C="$OUT/deployment-guide-counters.txt"
echo; echo '## [ours] is it "collecting telemetry from each node"?'; cat "$D"; echo ---; cat "$C"
echo '--- errors and warnings, daemonset'; grep -E $'\t(error|warn)\t' "$OUT/daemonset-guide.log" | cut -c1-600 | sort -u -k3 | head -20
echo '--- errors and warnings, deployment'; grep -E $'\t(error|warn)\t' "$OUT/deployment-guide.log" | cut -c1-600 | sort -u -k3 | head -20
FL=$(sum "$D" receiver_accepted_log_records file_log); [ "$FL" = 0 ] && FL=$(sum "$D" receiver_accepted_log_records filelog)
TR=$(sum "$D" receiver_accepted_spans otlp)
note 3a 'kubelet metrics' - 'gathers node, pod and container metrics from the kubelet' "kubelet_stats metric points accepted in 2 minutes: $KM; log lines naming kubeletstats errors: $(grep -c -i 'error scraping' "$OUT/daemonset-guide.log")"
note 3b 'pod logs' - 'collects logs written to stdout/stderr' "log records accepted: $FL"
note 3c 'OTLP from a pod' - 'receives traces, metrics and logs in OTLP' "spans accepted: $TR"
note 4a 'cluster metrics' - 'collects cluster metrics' "k8s_cluster metric points accepted: $(sum "$C" receiver_accepted_metric_points k8s_cluster)"
note 4b 'events' - 'collects events' "log records accepted from all receivers: $(grep -E '^otelcol_receiver_accepted_log_records' "$C" | awk '{s+=$NF} END{printf "%d", s}')"

if [ "$KM" = 0 ]; then
  echo; echo '## [ours] workaround test: the same values plus insecure_skip_verify for the kubelet certificate'
  cat > "$OUT/values-workaround.yaml" <<'Y'
config:
  receivers:
    kubeletstats:
      insecure_skip_verify: true
Y
  helm upgrade otel-collector open-telemetry/opentelemetry-collector --values values-daemonset.yaml --values "$OUT/values-workaround.yaml" >/dev/null; echo "[exit $?]"
  kubectl rollout status daemonset -l app.kubernetes.io/instance=otel-collector --timeout=300s; sleep 75
  measure workaround; cat "$OUT/daemonset-workaround-counters.txt"
  note W1 'insecure_skip_verify: true' - '(not in the guide)' "kubelet_stats metric points accepted: $(sum "$OUT/daemonset-workaround-counters.txt" receiver_accepted_metric_points kubelet_stats)"
  echo; echo '## [ours] second way: kubelet certificate signed by the cluster CA, and the guide values unchanged'
  kind delete cluster
  kind create cluster --config kind-signed-kubelet-cert.yaml
  kubectl wait --for=condition=Ready node --all --timeout=180s
  until kubectl get sa default >/dev/null 2>&1; do sleep 1; done
  for i in $(seq 1 30); do kubectl get csr --no-headers 2>/dev/null | grep kubelet-serving | grep -q Pending && break; sleep 2; done
  kubectl get csr; kubectl get csr --no-headers | awk '/kubelet-serving/ && /Pending/{print $1}' | xargs -r kubectl certificate approve
  sleep 15
  helm install otel-collector open-telemetry/opentelemetry-collector --values values-daemonset.yaml >/dev/null; echo "[exit $?]"
  kubectl rollout status daemonset -l app.kubernetes.io/instance=otel-collector --timeout=300s; sleep 75
  measure signed-cert; cat "$OUT/daemonset-signed-cert-counters.txt"
  note W2 'serverTLSBootstrap + approved CSR, guide values unchanged' - '(not in the guide)' "kubelet_stats metric points accepted: $(sum "$OUT/daemonset-signed-cert-counters.txt" receiver_accepted_metric_points kubelet_stats)"
fi
echo; echo '## summary'; cat "$OUT/steps.tsv"
echo "LAB COMPLETE $(date -u +%FT%TZ)"
[ "${KEEP:-0}" = 1 ] || kind delete cluster
