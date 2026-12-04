#!/usr/bin/env bash
# Runs every step of the lab against the current kubectl context.
# Make a throwaway cluster first:  kind create cluster --name apply-lab --config kind.yaml
# Output goes to the terminal and to evidence/ (run.log and results.tsv).
set -uo pipefail
cd "$(dirname "$0")"
NS=${NS:-apply-lab}
OUT=${OUT:-evidence}
mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1

k() { kubectl -n "$NS" "$@"; }
need() { command -v "$1" >/dev/null || { echo "missing: $1"; exit 1; }; }
need kubectl; need jq

# ---- what we read after every step -------------------------------------------------
pods_of() { k get pods -l app="$1" -o json | jq -r '.items[] | select(.metadata.deletionTimestamp==null) | .metadata.name' | sort; }
hash_of() { k get rs -l app="$1" -o json | jq -r '[.items[] | select(.spec.replicas>0) | .metadata.labels["pod-template-hash"]] | sort | join(",")'; }
rs_live() { k get rs -l app="$1" -o json | jq '[.items[] | select(.status.replicas>0)] | length'; }
gen() { k get deploy "$1" -o jsonpath='{.metadata.generation}'; }
dep() { k get deploy "${2:-orders-api}" -o json | jq -r "$1"; }
spec_jto() { dep '.spec.template.spec.containers[] | select(.name=="app") | (.env // [])[] | select(.name=="JAVA_TOOL_OPTIONS") | .value' "${1:-orders-api}"; }
spec_jo() { dep '[.spec.template.spec.containers[] | select(.name=="app") | (.env // [])[] | select(.name=="_JAVA_OPTIONS") | .value] | first // "absent"' "${1:-orders-api}"; }
spec_init() { dep '[(.spec.template.spec.initContainers // [])[].name] | join(",") | if .=="" then "none" else . end' "${1:-orders-api}"; }
spec_state() { dep '.metadata.annotations["example.com/agent-state"] // "absent"' "${1:-orders-api}"; }
spec_restart() { dep '.spec.template.metadata.annotations["kubectl.kubernetes.io/restartedAt"] // "absent"'; }
pod_env() {
  local p; p=$(pods_of "${1:-orders-api}" | head -1)
  k exec "$p" -c app -- sh -c 'printf "JAVA_TOOL_OPTIONS=%s | _JAVA_OPTIONS=%s | APP_COLOR=%s | /agent/agent.jar=%s" "$JAVA_TOOL_OPTIONS" "${_JAVA_OPTIONS:-absent}" "${APP_COLOR:-absent}" "$([ -f /agent/agent.jar ] && echo present || echo absent)"'
}

# Wait until the Deployment has exactly $2 pods and none are terminating.
settle() {
  k rollout status deploy/"$1" --timeout=180s >/dev/null 2>&1 || echo "WARN rollout status failed for $1"
  for _ in $(seq 1 90); do
    local live total
    live=$(pods_of "$1" | grep -c . || true)
    total=$(k get pods -l app="$1" --no-headers 2>/dev/null | grep -c . || true)
    if [ "$live" = "$2" ] && [ "$total" = "$2" ] && [ "$(rs_live "$1")" = 1 ]; then return 0; fi
    sleep 2
  done
  echo "WARN $1 did not settle at $2 pods"
}

printf 'step\taction\tkubectl_said\ttemplate_hash_before\ttemplate_hash_after\tgeneration_before\tgeneration_after\tpods_replaced\treplicasets_with_pods\tspec_JAVA_TOOL_OPTIONS\tspec__JAVA_OPTIONS\tspec_init_containers\tdeployment_annotation_agent_state\ttemplate_restartedAt\tpod_env\n' > "$OUT/results.tsv"

# step <id> <what it is> <command...>: run it, wait, and count what changed for orders-api
step() {
  local id=$1 what=$2; shift 2
  local before hb gb said rc after ha ga replaced
  before=$(pods_of orders-api); hb=$(hash_of orders-api); gb=$(gen orders-api)
  said=$("$@" 2>&1); rc=$?
  said=$(echo "$said" | tr '\n' ' ' | sed 's/ *$//')
  sleep 5   # give the Deployment controller time to act, if it is going to
  settle orders-api 3
  after=$(pods_of orders-api); ha=$(hash_of orders-api); ga=$(gen orders-api)
  replaced=$(comm -23 <(echo "$before") <(echo "$after") | grep -c . || true)
  local jto jo init st ra env rs
  jto=$(spec_jto); jo=$(spec_jo); init=$(spec_init); st=$(spec_state); ra=$(spec_restart); env=$(pod_env); rs=$(rs_live orders-api)
  echo
  echo "== STEP $id: $what"
  echo "   command: $*  (exit $rc)"
  echo "   kubectl said: $said"
  echo "   pod template hash: $hb -> $ha | generation: $gb -> $ga | pods replaced: $replaced of 3 | ReplicaSets with pods: $rs"
  echo "   Deployment spec: JAVA_TOOL_OPTIONS=\"$jto\" | _JAVA_OPTIONS=\"$jo\" | init containers: $init | annotation example.com/agent-state: $st | template restartedAt: $ra"
  echo "   running pod sees: $env"
  echo "   pods now: $(echo "$after" | paste -sd' ')"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$what" "$said" "$hb" "$ha" "$gb" "$ga" "$replaced" "$rs" "$jto" "$jo" "$init" "$st" "$ra" "$env" >> "$OUT/results.tsv"
}

echo "== versions"
kubectl version 2>&1 | sed 's/^/   /'
command -v kind >/dev/null && echo "   $(kind version)"
echo "   started $(date -u +%FT%TZ)"

kubectl delete ns "$NS" --ignore-not-found --wait=true >/dev/null
kubectl create ns "$NS" >/dev/null
k apply -f k8s/configmap-v1.yaml >/dev/null

# ---- Part 1: one Deployment, a dozen applies ----------------------------------------
step 0  "first apply of the Git file (busybox 1.36.1)"          k apply -f steps/01-start.yaml
step 1  "same file again, nothing changed"                       k apply -f steps/01-start.yaml
step 2  "add an annotation to the Deployment's own metadata"     k apply -f steps/02-team-annotation.yaml
step 3  "change the image to busybox 1.37.0"                     k apply -f steps/03-image-1.37.yaml
step 4  "agent installer patches the Deployment in place"        k patch deploy orders-api --type strategic --field-manager agent-injector --patch-file k8s/injector-patch.yaml

echo
echo "== PREVIEW before re-applying the unchanged Git file: kubectl diff -f steps/03-image-1.37.yaml"
k diff -f steps/03-image-1.37.yaml > "$OUT/diff-before-step5.txt" 2>&1; echo "   kubectl diff exit code: $? (1 means it found differences)"
grep -E '^[-+] ' "$OUT/diff-before-step5.txt" | grep -v -E 'generation|^[-+]  *(time|uid|resourceVersion):' | sed 's/^/   /'

step 5  "re-apply the unchanged Git file (03)"                   k apply -f steps/03-image-1.37.yaml
step 6  "kubectl rollout restart"                                k rollout restart deploy/orders-api
step 7  "re-apply the unchanged Git file (03) after the restart" k apply -f steps/03-image-1.37.yaml
step 8  "change the ConfigMap the pods read (blue -> green)"     k apply -f k8s/configmap-v2.yaml
step 9  "add checksum/config under spec.template.metadata"       k apply -f steps/04-config-checksum.yaml

echo
want=$(sha256sum k8s/configmap-v2.yaml | cut -c1-16); have=$(grep -o 'checksum/config: "[0-9a-f]*"' steps/04-config-checksum.yaml | grep -o '[0-9a-f]\{16\}')
echo "== checksum in 04-config-checksum.yaml: $have, sha256 of configmap-v2.yaml: $want"

# ---- Part 2: kubectl scale, then apply a file without replicas -----------------------
echo
echo "== SCALE: a file with no replicas field, kubectl scale, then apply again"
k apply -f k8s/scale-demo.yaml >/dev/null; k rollout status deploy/scale-demo --timeout=120s >/dev/null
first=$(pods_of scale-demo)
echo "   after first apply: spec.replicas=$(dep .spec.replicas scale-demo), pods: $(echo "$first" | paste -sd' ')"
echo "   kubectl scale: $(k scale deploy/scale-demo --replicas=3 2>&1)"
k rollout status deploy/scale-demo --timeout=120s >/dev/null; sleep 3
echo "   after scale: spec.replicas=$(dep .spec.replicas scale-demo), pods: $(pods_of scale-demo | paste -sd' ')"
said=$(k apply -f k8s/scale-demo.yaml 2>&1); sleep 5
now=$(pods_of scale-demo)
echo "   re-apply said: $said"
echo "   after re-apply: spec.replicas=$(dep .spec.replicas scale-demo), pods: $(echo "$now" | paste -sd' '), first pod still running: $(echo "$now" | grep -qx "$first" && echo yes || echo no)"

# ---- Part 3: the same patch, with server-side apply ----------------------------------
echo
echo "== SERVER-SIDE APPLY: kubectl apply --server-side --field-manager gitops"
k apply --server-side --field-manager gitops -f k8s/ssa-demo.yaml 2>&1 | sed 's/^/   first apply: /'
settle ssa-demo 1
echo "   patch: $(k patch deploy ssa-demo --type strategic --field-manager agent-injector --patch-file k8s/injector-patch.yaml 2>&1)"
settle ssa-demo 1
echo "   after patch: JAVA_TOOL_OPTIONS=\"$(spec_jto ssa-demo)\" | _JAVA_OPTIONS=\"$(spec_jo ssa-demo)\" | init: $(spec_init ssa-demo)"
said=$(k apply --server-side --field-manager gitops -f k8s/ssa-demo.yaml 2>&1); rc=$?
echo "   re-apply (no force), exit $rc:"; echo "$said" | sed 's/^/     /'
echo "   after re-apply: JAVA_TOOL_OPTIONS=\"$(spec_jto ssa-demo)\" | _JAVA_OPTIONS=\"$(spec_jo ssa-demo)\""
said=$(k apply --server-side --field-manager gitops --force-conflicts -f k8s/ssa-demo.yaml 2>&1); rc=$?
settle ssa-demo 1
echo "   re-apply --force-conflicts, exit $rc: $said"
echo "   after force: JAVA_TOOL_OPTIONS=\"$(spec_jto ssa-demo)\" | _JAVA_OPTIONS=\"$(spec_jo ssa-demo)\" | init: $(spec_init ssa-demo) | annotation example.com/agent-state: $(spec_state ssa-demo)"
echo "   running pod sees: $(pod_env ssa-demo)"

echo
echo "== done $(date -u +%FT%TZ)"
