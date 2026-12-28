#!/usr/bin/env bash
# Follows cert-manager's "kubectl apply" installation page word for word, in order, on a throwaway kind cluster:
# install from the release manifest, check the pods, install cmctl (its Linux "Manual Installation" route), wait for
# the API with cmctl, issue the page's self-signed test certificate, clean up, then the page's uninstall steps.
# Guide: https://cert-manager.io/docs/installation/kubectl/ (live page read 28 Dec 2026: v1.22.0)
# Source read: guide-as-read/ = cert-manager/website master 360e100d (22 Dec 2026):
#   content/docs/installation/kubectl.md blob 0a5e17c, content/docs/reference/cmctl.md blob 3f90bf9,
#   content/docs/variables.json blob 7a227d4 (cert_manager_latest_version v1.22.0).
# Anything marked [ours] is not in the guide: the kind cluster (the page's "supported version of Kubernetes"),
# asking once right away and once after a wait, reading what the page asks you to look at, putting vX.Y.Z = the
# running version into the uninstall line, and checking what is left afterwards. No cloud, no secrets.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kind kubectl curl openssl; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-400; }
V=v1.22.0   # the page's [[VAR::cert_manager_latest_version]], from variables.json; the live page shows v1.22.0

echo "guide: https://cert-manager.io/docs/installation/kubectl/"
echo "read: 2026-12-28, cert-manager/website master 360e100d, kubectl.md blob 0a5e17c, cmctl.md blob 3f90bf9"
echo "run started $(date -u +%FT%TZ)"
{ kind version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; . /etc/os-release; echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; echo "go on PATH: $(command -v go || echo none)"; go version 2>&1; } 2>&1 | tee "$OUT/versions.txt"

run 0 'kind create cluster'   # [ours] the page's prerequisite: a supported Kubernetes
[ $RC = 0 ] || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
kubectl wait --for=condition=Ready node --all --timeout=180s   # [ours]
kubectl version 2>&1 | tee -a "$OUT/versions.txt"
WORK=$(mktemp -d); cd "$WORK"

# ---------- 1. Install from the cert-manager release manifest
run 1 "kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/$V/cert-manager.yaml" 2>&1 | tee "$OUT/apply.txt"
RC1=$(grep -o '^\[exit [0-9]*' "$OUT/apply.txt" | tail -1 | tr -dc 0-9)
note 1 "kubectl apply -f .../releases/download/$V/cert-manager.yaml" "$RC1" 'CRDs, cert-manager, cainjector and webhook installed into namespace cert-manager' "exit $RC1; $(grep -c ' created' "$OUT/apply.txt") created lines, $(grep -c 'customresourcedefinition' "$OUT/apply.txt") CRDs; $(grep -iE 'error|warning' "$OUT/apply.txt" | one)"
[ "$RC1" = 0 ] || { echo "LAB INCOMPLETE: install failed"; kind delete cluster; exit 1; }

run 2 'kubectl get pods --namespace cert-manager'   # first ask right away [ours: the timing]
FIRST=$(kubectl get pods -n cert-manager --no-headers 2>&1 | awk '{print $1" "$2" "$3}' | sed -E 's/-[a-z0-9]+-[a-z0-9]+ / /' | one)
note 2a 'kubectl get pods --namespace cert-manager (right away)' $RC 'cert-manager, cert-manager-cainjector, cert-manager-webhook 1/1 Running (webhook may take longer)' "$FIRST"

# ---------- 2. (optional) Wait for the webhook: install cmctl first (cmctl page, Manual Installation, Linux)
run 3 'OS=$(go env GOOS); ARCH=$(go env GOARCH); curl -fsSL -o cmctl https://github.com/cert-manager/cmctl/releases/latest/download/cmctl_${OS}_${ARCH}
chmod +x cmctl
sudo mv cmctl /usr/local/bin' 2>&1 | tee "$OUT/cmctl-install.txt"
RC3=$(grep -o '^\[exit [0-9]*' "$OUT/cmctl-install.txt" | tail -1 | tr -dc 0-9)
note 3 'OS=$(go env GOOS); ARCH=$(go env GOARCH); curl ... cmctl_${OS}_${ARCH}; chmod; sudo mv' "$RC3" 'cmctl in /usr/local/bin' "exit $RC3; OS=$(go env GOOS 2>&1) ARCH=$(go env GOARCH 2>&1); $(command -v cmctl || echo 'no cmctl'); $(file /usr/local/bin/cmctl 2>&1 | cut -c1-120)"
cmctl version --client 2>&1 | tee -a "$OUT/versions.txt"

run 4 'cmctl help' 2>&1 | tee "$OUT/cmctl-help.txt"
CMDS=$(awk '/Available Commands:/{f=1;next} f&&/^  [a-z]/{print $1} f&&/^$/{if(n++)exit}' "$OUT/cmctl-help.txt" | one)
note 4 'cmctl help' "$(grep -o '^\[exit [0-9]*' "$OUT/cmctl-help.txt" | tr -dc 0-9)" 'approve check completion convert create deny experimental help inspect renew status upgrade version' "$CMDS"

run 5 'cmctl check api' 2>&1 | tee "$OUT/check-api-1.txt"
note 5 'cmctl check api' "$(grep -o '^\[exit [0-9]*' "$OUT/check-api-1.txt" | tr -dc 0-9)" 'The cert-manager API is ready (when ready)' "$(grep -v '^\(##\|\$\|\[exit\)' "$OUT/check-api-1.txt" | one)"

T=$(date +%s)
run 6 'cmctl check api --wait=2m' 2>&1 | tee "$OUT/check-api-wait.txt"
note 6 'cmctl check api --wait=2m' "$(grep -o '^\[exit [0-9]*' "$OUT/check-api-wait.txt" | tr -dc 0-9)" 'Not ready: ... lines, then The cert-manager API is ready' "after $(( $(date +%s)-T )) s: $(grep -v '^\(##\|\$\|\[exit\)' "$OUT/check-api-wait.txt" | sort | uniq -c | one)"

kubectl wait --for=condition=Available deploy --all -n cert-manager --timeout=300s   # [ours]
run 2b 'kubectl get pods --namespace cert-manager'
note 2b 'kubectl get pods --namespace cert-manager (after the wait)' $RC 'three pods 1/1 Running' "$(kubectl get pods -n cert-manager --no-headers | awk '{print $1" "$2" "$3}' | sed -E 's/-[a-z0-9]+-[a-z0-9]+ / /' | one)"
kubectl get deploy -n cert-manager -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}' | tee -a "$OUT/versions.txt"
cmctl version 2>&1 | tee -a "$OUT/versions.txt"

# ---------- 2. (optional) End-to-end verify the installation
run 7 'cat <<EOF > test-resources.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: cert-manager-test
---
apiVersion: cert-manager.io/v1
kind: Issuer
metadata:
  name: test-selfsigned
  namespace: cert-manager-test
spec:
  selfSigned: {}
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: selfsigned-cert
  namespace: cert-manager-test
spec:
  dnsNames:
    - example.com
  secretName: selfsigned-cert-tls
  issuerRef:
    name: test-selfsigned
EOF'
cp test-resources.yaml "$OUT/test-resources.yaml"
note 7 'cat <<EOF > test-resources.yaml ...' $RC 'file written' "exit $RC; $(wc -l < test-resources.yaml) lines"

run 8 'kubectl apply -f test-resources.yaml'
note 8 'kubectl apply -f test-resources.yaml' $RC 'namespace, issuer, certificate created' "exit $RC"

run 9 'kubectl describe certificate -n cert-manager-test' 2>&1 | tee "$OUT/describe-first.txt"   # right away [ours: timing]
T=$(date +%s); kubectl wait --for=condition=Ready certificate/selfsigned-cert -n cert-manager-test --timeout=120s; echo "[ours] Ready after $(( $(date +%s)-T )) s more"
run 9b 'kubectl describe certificate -n cert-manager-test' 2>&1 | tee "$OUT/describe.txt"
D=$OUT/describe.txt
note 9 'kubectl describe certificate -n cert-manager-test' "$(grep -o '^\[exit [0-9]*' "$D" | tr -dc 0-9)" 'Spec: Common Name: example.com; Status Ready True, Reason Ready, Message Certificate is up to date and has not expired; Event Normal CertIssued "Certificate issued successfully"' "common name line: $(grep -c 'Common Name' "$D"); dns names: $(grep -A1 'Dns Names' "$D" | tail -1 | one); ready: $(grep -E 'Message:|Reason:|Status: ' "$D" | one); events: $(sed -n '/^Events:/,$p' "$D" | grep -E 'Normal|Warning' | awk '{print $2}' | one)"
# [ours] what the secret holds
kubectl get secret selfsigned-cert-tls -n cert-manager-test -o jsonpath='{.data.tls\.crt}' | base64 -d | openssl x509 -noout -subject -issuer -ext subjectAltName -dates 2>&1 | tee "$OUT/cert.txt"

run 10 'kubectl delete -f test-resources.yaml'
note 10 'kubectl delete -f test-resources.yaml' $RC 'test resources deleted' "exit $RC; namespace: $(kubectl get ns cert-manager-test --no-headers 2>&1 | one)"

# ---------- Uninstalling
run 11 'kubectl get Issuers,ClusterIssuers,Certificates,CertificateRequests,Orders,Challenges --all-namespaces' 2>&1 | tee "$OUT/leftover-resources.txt"
note 11 'kubectl get Issuers,ClusterIssuers,Certificates,CertificateRequests,Orders,Challenges --all-namespaces' "$(grep -o '^\[exit [0-9]*' "$OUT/leftover-resources.txt" | tr -dc 0-9)" 'lists any cert-manager resources left (none expected after clean-up)' "$(grep -v '^\(##\|\$\|\[exit\)' "$OUT/leftover-resources.txt" | one)"

echo "[ours] leases before uninstall:"; kubectl get lease -A 2>&1 | grep -iE 'NAMESPACE|cert-manager' | tee "$OUT/leases-before.txt"
RUNV=$(kubectl get deploy cert-manager -n cert-manager -o jsonpath='{.spec.template.spec.containers[0].image}' | sed 's/.*://'); echo "[ours] running version for vX.Y.Z: $RUNV"
run 12 "kubectl delete -f https://github.com/cert-manager/cert-manager/releases/download/$RUNV/cert-manager.yaml" 2>&1 | tee "$OUT/uninstall.txt"
note 12 "kubectl delete -f .../releases/download/vX.Y.Z/cert-manager.yaml (vX.Y.Z=$RUNV)" "$(grep -o '^\[exit [0-9]*' "$OUT/uninstall.txt" | tr -dc 0-9)" 'everything from the manifest removed, CRDs included' "$(grep -c ' deleted' "$OUT/uninstall.txt") deleted lines; $(grep -iE 'error|not found' "$OUT/uninstall.txt" | one)"

run 13 'kubectl delete lease -n kube-system cert-manager-cainjector-leader-election cert-manager-controller' 2>&1 | tee "$OUT/lease-delete.txt"
note 13 'kubectl delete lease -n kube-system cert-manager-cainjector-leader-election cert-manager-controller' "$(grep -o '^\[exit [0-9]*' "$OUT/lease-delete.txt" | tr -dc 0-9)" 'the two leader-election leases deleted' "$(grep -v '^\(##\|\$\|\[exit\)' "$OUT/lease-delete.txt" | one)"

echo; echo "[ours] what is left:"
{ echo "namespace: $(kubectl get ns cert-manager --no-headers 2>&1)"
  echo "crds: $(kubectl get crd -o name | grep -c cert-manager.io)"
  echo "webhooks: $(kubectl get mutatingwebhookconfigurations,validatingwebhookconfigurations -o name | grep -c cert-manager)"
  echo "apiservice v1beta1.webhook.cert-manager.io: $(kubectl get apiservice v1beta1.webhook.cert-manager.io --no-headers 2>&1)"
  echo "leases: $(kubectl get lease -A --no-headers 2>&1 | grep -c cert-manager)"
  echo "cluster roles/bindings: $(kubectl get clusterrole,clusterrolebinding -o name | grep -c cert-manager)"
  echo "kube-system roles/bindings: $(kubectl get role,rolebinding -n kube-system -o name | grep -c cert-manager)"; } 2>&1 | tee "$OUT/left.txt"
note 14 '[ours] what is left after uninstall' 0 'nothing from cert-manager (the page: leases are not removed automatically, delete them by hand)' "$(one < "$OUT/left.txt")"

# ---------- [ours] the cmctl page's other Linux route: Homebrew (if the runner has it)
if command -v brew >/dev/null; then
  T=$(date +%s)
  run 15 'brew install cmctl' > "$OUT/brew.txt" 2>&1
  BC="$(brew --prefix)/bin/cmctl"
  note 15 'brew install cmctl' "$(grep -o '^\[exit [0-9]*' "$OUT/brew.txt" | tr -dc 0-9)" 'cmctl installed (with shell completion)' "after $(( $(date +%s)-T )) s; $("$BC" version --client 2>&1 | one)"
  tail -5 "$OUT/brew.txt"
else
  note 15 'brew install cmctl' - 'cmctl installed' 'no brew on this runner, not tried'
fi

kind delete cluster
echo; echo "===== steps"; column -t -s $'\t' "$OUT/steps.tsv" 2>/dev/null || cat "$OUT/steps.tsv"
echo "run finished $(date -u +%FT%TZ)"
