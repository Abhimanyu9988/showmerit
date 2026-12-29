#!/usr/bin/env bash
# Follows Kyverno's "Quick Start Guides" page word for word, in order, on a throwaway kind cluster: Helm install,
# Validate (ValidatingPolicy), Mutate (MutatingPolicy), Generate (GeneratingPolicy with a dummy Secret), then the
# page's uninstall.
# Guide: https://kyverno.io/docs/introduction/quick-start/ (live page read 29 Dec 2026, same commands as the source)
# Source read: guide-as-read/quick-start.md = kyverno/website main 6bd4ae97 (22 Dec 2026),
#   src/content/docs/docs/introduction/quick-start.md blob afd5e71 (last changed fd5f9c0, 7 Nov 2026, #2259).
# The commands come straight from that file: blocks.py [ours] cuts its ```sh blocks into single commands, and each
# one runs as written. Anything marked [ours] is not in the guide: the kind cluster, a wait after helm install,
# a 300 s cap per command, waiting for Pods, reading what the page asks you to look at, a second try after a wait
# when a policy did nothing right away, and checking what is left afterwards. No cloud, no secrets (the page's
# Secret is its own dummy with a .invalid registry).
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kind kubectl helm python3; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

CMDS=$(mktemp -d); python3 blocks.py guide-as-read/quick-start.md "$CMDS" | tee "$OUT/commands.tsv"
[ "$(wc -l < "$OUT/commands.tsv")" = 35 ] || { echo "LAB INCOMPLETE: expected 35 commands"; exit 1; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-500; }
# run ID: print the guide's command, run it as written (300 s cap [ours]), keep its output and exit code
run() { echo; echo "## $1 ($(date -u +%T))"; sed 's/^/$ /' "$CMDS/$1.sh"
  timeout 300 bash "$CMDS/$1.sh" > "$OUT/$1.txt" 2>&1; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$(head -1 "$CMDS/$1.sh" 2>/dev/null || echo "$1")" "$2" "$3" "$4" >> "$OUT/steps.tsv"
  echo "-> guide says: $3"; echo "-> happened:   $4"; }
said() { one < "$OUT/$1.txt"; }
step() { run "$1"; note "$1" "$RC" "$2" "exit $RC; $(said "$1")"; }

echo "guide: https://kyverno.io/docs/introduction/quick-start/"
echo "read: 2026-12-29, kyverno/website main 6bd4ae97, quick-start.md blob afd5e71"
echo "run started $(date -u +%FT%TZ)"
{ kind version; kubectl version --client; helm version; docker version --format 'docker {{.Server.Version}}'; . /etc/os-release; echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; } 2>&1 | tee "$OUT/versions.txt"

echo; echo "## [ours] kind create cluster"
kind create cluster || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
kubectl wait --for=condition=Ready node --all --timeout=180s
kubectl version 2>&1 | tee -a "$OUT/versions.txt"
WORK=$(mktemp -d); cd "$WORK"

# ---------- Install
step b1c1 '"kyverno" has been added to your repositories'
step b1c2 'repository list updated'
step b1c3 'Kyverno installed in namespace kyverno'
helm list -n kyverno 2>&1 | tee -a "$OUT/versions.txt"
T=$(date +%s); kubectl wait --for=condition=Available deploy --all -n kyverno --timeout=300s   # [ours]
echo "[ours] all Kyverno deployments Available $(( $(date +%s)-T )) s after helm install returned"
kubectl get deploy -n kyverno -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}' | tee -a "$OUT/versions.txt"
kubectl get crd -o name | grep -c 'kyverno.io' | sed 's/^/[ours] kyverno.io CRDs after install: /' | tee -a "$OUT/versions.txt"
kubectl api-resources --api-group=policies.kyverno.io -o wide 2>&1 | tee "$OUT/api-resources.txt"
# [ours] Run 52460284905 (both attempts): step b3c1 was refused with "failed calling webhook validate-policy.kyverno.svc
# ... connection refused" 0 s after the deployments were Available. Second pass, cause removed: ask the API server
# with --dry-run=server (nothing is created) every 2 s until the page's policy would be accepted, then follow the
# page from b2c1 as before. Writes probe.txt: the seconds from the end of helm install and from Available.
DRY=$(mktemp); sed '1s/kubectl create -f-/kubectl create --dry-run=server -f-/' "$CMDS/b3c1.sh" > "$DRY"
TA=$(date +%s); first=""; : > "$OUT/probe.txt"
for i in $(seq 1 90); do
  r=$(bash "$DRY" 2>&1); rc=$?
  echo "t+$(( $(date +%s)-TA ))s after Available, exit $rc: $(echo "$r" | one | cut -c1-200)" >> "$OUT/probe.txt"
  [ $rc = 0 ] && { first=$(( $(date +%s)-TA )); break; }; sleep 2; done
kubectl get endpointslices -n kyverno -o wide 2>&1 >> "$OUT/probe.txt"
uniq -c -f2 "$OUT/probe.txt" | head -20
note probe-ours "${first:-none}" '(not on the page) when would the first policy be accepted?' "first accepted ${first:-never} s after all deployments were Available ($(( TA-T )) s after helm install returned); $(grep -c 'exit 1' "$OUT/probe.txt") refused tries before"

# ---------- Validate Resources
step b2c1 'namespace/quick-start-validation created'
step b3c1 'ValidatingPolicy require-labels created (policies.kyverno.io/v1)'
step b4c1 "denied with the message: label 'team' is required"
DENIED_FIRST=$(grep -c "label 'team' is required" "$OUT/b4c1.txt")
kubectl get validatingpolicy require-labels -o yaml > "$OUT/vpol-status.yaml" 2>&1
if [ "$DENIED_FIRST" = 0 ]; then   # [ours] not denied right away: was it timing?
  kubectl -n quick-start-validation get deploy,pods 2>&1 | tee "$OUT/b4-ours-what-exists.txt"
  kubectl wait --for='jsonpath={.status.conditionStatus.ready}=true' validatingpolicy/require-labels --timeout=120s
  sleep 10
  echo '$ [ours] kubectl -n quick-start-validation create deployment nginx-ours --image=nginx'
  kubectl -n quick-start-validation create deployment nginx-ours --image=nginx > "$OUT/b4-ours-retry.txt" 2>&1; R=$?; cat "$OUT/b4-ours-retry.txt"
  note b4-ours-retry "$R" "(after the policy is ready) denied: label 'team' is required" "exit $R; $(one < "$OUT/b4-ours-retry.txt")"
  kubectl get validatingpolicy require-labels -o yaml > "$OUT/vpol-status-after-wait.yaml" 2>&1
fi
step b5c1 'pod/nginx created (compliant, allowed)'
kubectl -n quick-start-validation wait --for=condition=Ready pod/nginx --timeout=120s   # [ours]
note b5-ours-pod 0 'the Pod runs' "$(kubectl -n quick-start-validation get pod nginx --show-labels --no-headers 2>&1 | one)"
kubectl -n quick-start-validation get deploy,pods 2>&1 | tee "$OUT/validation-namespace.txt"
step b6c1 'validatingpolicy deleted'
step b6c2 'namespace deleted (with the Deployment, if allowed, and the Pod)'

# ---------- Mutate Resources
step b7c1 'namespace/quick-start-mutation created'
step b8c1 'MutatingPolicy add-labels created (policies.kyverno.io/v1)'
step b9c1 'pod/redis created'
step b10c1 'LABELS include team=bravo (added by Kyverno)'
if ! grep -q 'team=bravo' "$OUT/b10c1.txt"; then   # [ours] not mutated right away: was it timing?
  kubectl get mutatingpolicy add-labels -o yaml > "$OUT/mpol-status.yaml" 2>&1
  kubectl wait --for='jsonpath={.status.conditionStatus.ready}=true' mutatingpolicy/add-labels --timeout=120s
  sleep 10
  kubectl -n quick-start-mutation run redis-ours --image registry.k8s.io/pause:3.10 > "$OUT/b10-ours-retry.txt" 2>&1
  kubectl -n quick-start-mutation get pod redis-ours --show-labels >> "$OUT/b10-ours-retry.txt" 2>&1; cat "$OUT/b10-ours-retry.txt"
  note b10-ours-retry - '(after the policy is ready) team=bravo added' "$(one < "$OUT/b10-ours-retry.txt")"
fi
step b11c1 'pod/newredis created'
step b12c1 'LABELS keep team=alpha (Kyverno did not add bravo)'
kubectl get mutatingpolicy add-labels -o yaml > "$OUT/mpol-status-end.yaml" 2>&1
step b13c1 'mutatingpolicy deleted'
step b13c2 'namespace deleted (both Pods with it)'

# ---------- Generate Resources
step b14c1 'namespace/quick-start-source created'
step b14c2 'secret/regcred created (dummy values)'
step b15c1 'two Roles, two RoleBindings and namespace quick-start-generated created'
step b16c1 'GeneratingPolicy sync-secrets created (policies.kyverno.io/v1)'
step b17c1 'condition met (policy ready)'
step b17c2 'namespace/quick-start-generated labeled'
step b18c1 'condition met (secret created)'
step b18c2 'regcred listed (generated from quick-start-source)'
{ for ns in quick-start-source quick-start-generated; do   # [ours] are the two Secrets the same?
    echo "$ns: $(kubectl -n $ns get secret regcred -o jsonpath='{.type} {.data.\.dockerconfigjson}' 2>&1 | sha256sum | cut -c1-16) labels=$(kubectl -n $ns get secret regcred -o jsonpath='{.metadata.labels}' 2>&1 | cut -c1-300)"; done; } | tee "$OUT/secret-compare.txt"
note b18-ours-same - 'the generated Secret is a copy of the source' "$(one < "$OUT/secret-compare.txt")"
kubectl get generatingpolicy sync-secrets -o yaml > "$OUT/gpol-status.yaml" 2>&1
kubectl get updaterequests -A 2>&1 | tee "$OUT/updaterequests.txt"
for i in 1 2 3 4 5 6 7 8; do step b19c$i 'clean-up command succeeds'; done

# ---------- Uninstall
step b20c1 'release "kyverno" uninstalled'
step b20c2 'namespace "kyverno" deleted'
echo; echo "[ours] what is left:"
{ echo "namespaces: $(kubectl get ns --no-headers 2>&1 | awk '{print $1}' | grep -E 'kyverno|quick-start' | one)"
  echo "kyverno.io CRDs: $(kubectl get crd -o name | grep -c 'kyverno.io')"
  echo "webhooks: $(kubectl get mutatingwebhookconfigurations,validatingwebhookconfigurations -o name 2>&1 | grep -i kyverno | one)"
  echo "admission policies: $(kubectl get validatingadmissionpolicies,validatingadmissionpolicybindings,mutatingadmissionpolicies,mutatingadmissionpolicybindings -o name 2>&1 | grep -iv 'error\|No resources' | one)"
  echo "cluster roles/bindings: $(kubectl get clusterrole,clusterrolebinding -o name | grep -c kyverno)"
  echo "policies left: $(kubectl get validatingpolicy,mutatingpolicy,generatingpolicy -A --no-headers 2>&1 | one)"; } 2>&1 | tee "$OUT/left.txt"
note left-ours 0 'release and namespace gone; Helm keeps some Kyverno CRDs' "$(one < "$OUT/left.txt")"
# [ours] does the cluster still accept new objects (no webhook left pointing at a deleted service)?
{ kubectl create namespace after-uninstall-check; kubectl -n after-uninstall-check run p --image registry.k8s.io/pause:3.10; echo "exit $?"; } > "$OUT/after-uninstall.txt" 2>&1
note after-ours "$(tail -1 "$OUT/after-uninstall.txt" | tr -dc 0-9)" 'a new namespace and Pod are accepted' "$(one < "$OUT/after-uninstall.txt")"
# [ours] the webhook configurations still there after uninstall: what do they catch, and do they block anything?
kubectl get mutatingwebhookconfigurations,validatingwebhookconfigurations -o name | grep -i kyverno | xargs -r kubectl get -o yaml > "$OUT/left-webhooks.yaml" 2>&1
kubectl get validatingwebhookconfigurations -o json | python3 -c 'import json,sys
for w in json.load(sys.stdin)["items"]:
  if "kyverno" not in w["metadata"]["name"]: continue
  for h in w.get("webhooks",[]): print(w["metadata"]["name"], h["name"], "failurePolicy="+h.get("failurePolicy",""), "service="+str(h["clientConfig"].get("service",{}).get("name")), "rules="+json.dumps(h.get("rules")), "objectSelector="+json.dumps(h.get("objectSelector")))' 2>&1 | tee "$OUT/left-webhooks.txt"
{ echo '$ kubectl -n after-uninstall-check create configmap ttl-check --from-literal=a=b, then label cleanup.kyverno.io/ttl=1h'
  kubectl -n after-uninstall-check create configmap ttl-check --from-literal=a=b; echo "exit $?"
  kubectl -n after-uninstall-check label configmap ttl-check cleanup.kyverno.io/ttl=1h; echo "exit $?"
  echo '$ kubectl -n after-uninstall-check run ttl-pod --image registry.k8s.io/pause:3.10 --labels cleanup.kyverno.io/ttl=1h'
  kubectl -n after-uninstall-check run ttl-pod --image registry.k8s.io/pause:3.10 --labels cleanup.kyverno.io/ttl=1h; echo "exit $?"; } > "$OUT/after-uninstall-ttl.txt" 2>&1
cat "$OUT/after-uninstall-ttl.txt"
note ttl-ours - '(not on the page) objects with the ttl label after uninstall' "$(one < "$OUT/after-uninstall-ttl.txt")"

kind delete cluster
echo; echo "===== steps"; column -t -s $'\t' "$OUT/steps.tsv" 2>/dev/null || cat "$OUT/steps.tsv"
echo "run finished $(date -u +%FT%TZ)"
