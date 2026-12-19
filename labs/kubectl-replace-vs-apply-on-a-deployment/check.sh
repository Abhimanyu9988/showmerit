#!/usr/bin/env bash
# kubectl replace next to kubectl apply, on the same Deployment, on Kubernetes 1.34.0 and 1.38.0.
# One command: makes a throwaway kind cluster per version, runs every case, deletes the cluster. No cloud account.
# Needs Docker, curl and jq; kind and kubectl are downloaded into ./bin. Results: $OUT (run.log, results.tsv, ready.tsv).
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
OUT=${OUT#labs/*/}
mkdir -p "$OUT" bin; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
for t in docker curl jq; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
KIND_VERSION=v0.33.0
curl -fsSLo bin/kind "https://github.com/kubernetes-sigs/kind/releases/download/$KIND_VERSION/kind-linux-amd64"
for v in v1.34.1 v1.38.0; do curl -fsSLo "bin/kubectl-$v" "https://dl.k8s.io/release/$v/bin/linux/amd64/kubectl"; done
chmod +x bin/*
FAILED=0
printf 'kubernetes\tcase\tcommand\texit\tkubectl_said\tpods_before\tpods_after\tpods_kept\ttemplate_changed\timage\tinstaller_parts_left\trestartedAt\tEXTRA_env\tlast_applied_copy\n' > "$OUT/results.tsv"
printf 'kubernetes\tcommand\tfewest_ready_pods_of_3\tsame_deployment_object\trevisions_before\trevisions_after\trollout_undo\n' > "$OUT/ready.tsv"
printf 'kubernetes\tcommand\tseconds_with_no_ready_pod\n' > "$OUT/times.tsv"

k() { "$KC" -n "$NS" "$@"; }
pods() { k get pods -o json | jq -r '.items[] | select(.metadata.deletionTimestamp==null) | .metadata.name' | sort; }
d() { k get deploy orders-api -o json 2>/dev/null | jq -r "$1"; }
# Wait until the Deployment has settled: as many pods as it asks for, all ready, none on the way out.
settle() {
  sleep 5
  k rollout status deploy/orders-api --timeout=180s >/dev/null 2>&1 || { echo "CHECK FAILED: rollout not finished in $NS"; FAILED=1; }
  local i want
  for i in $(seq 1 90); do
    want=$(d .spec.replicas)
    if [ "$(k get pods -o json | jq '.items|length')" = "$want" ] && [ "$(d '.status.readyReplicas // 0')" = "$want" ]; then return 0; fi
    sleep 2
  done
  echo "CHECK FAILED: $NS did not settle"; FAILED=1
}
newns() { NS=$1; "$KC" create ns "$NS" >/dev/null; }
quiet() { "$@" >/dev/null 2>&1 || { echo "CHECK FAILED: set-up step: $*"; FAILED=1; }; }
# measure <case> <words for the table> <command...>
measure() {
  local case=$1 words=$2; shift 2
  local b hb said rc a ha kept left
  b=$(pods); hb=$(d '.spec.template|tojson')
  said=$("$@" 2>&1); rc=$?
  said=$(printf '%s' "$said" | tr '\n\t' '  ')
  settle
  a=$(pods); ha=$(d '.spec.template|tojson'); kept=$(comm -12 <(echo "$b") <(echo "$a") | grep -c .)
  left=$(d '[(if (.spec.template.spec.initContainers//[])|length>0 then "init container" else empty end),
             (if (.spec.template.spec.volumes//[])|length>0 then "volume" else empty end),
             (if ([.spec.template.spec.containers[0].env[]|select(.name=="_JAVA_OPTIONS")]|length)>0 then "_JAVA_OPTIONS" else empty end),
             (if ([.spec.template.spec.containers[0].env[]|select(.name=="JAVA_TOOL_OPTIONS" and (.value|test("javaagent")))]|length)>0 then "-javaagent in JAVA_TOOL_OPTIONS" else empty end),
             (if .metadata.annotations["example.com/agent-state"] then "annotation" else empty end)]|if length==0 then "none" else join(", ") end')
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$V" "$case" "$words" "$rc" "$said" \
    "$(echo "$b" | grep -c .)" "$(echo "$a" | grep -c .)" "$kept" "$([ "$hb" = "$ha" ] && echo no || echo yes)" \
    "$(d '.spec.template.spec.containers[0].image')" "$left" \
    "$(d 'if .spec.template.metadata.annotations["kubectl.kubernetes.io/restartedAt"] then "there" else "gone or never set" end')" \
    "$(d 'if ([.spec.template.spec.containers[0].env[]|select(.name=="EXTRA")]|length)>0 then "there" else "absent" end')" \
    "$(d 'if .metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"] then "there" else "missing" end')" | tee -a "$OUT/results.tsv"
}
F=k8s

cases() {
  local verb
  for verb in apply replace; do
    newns "same-$verb";  quiet k apply -f $F/base.yaml; settle
    measure "same file again" "kubectl $verb -f base.yaml" k $verb -f $F/base.yaml

    newns "image-$verb"; quiet k apply -f $F/base.yaml; settle
    measure "new image" "kubectl $verb -f new-image.yaml" k $verb -f $F/new-image.yaml

    newns "patched-$verb"; quiet k apply -f $F/base.yaml; settle
    quiet k patch deploy orders-api --type strategic --field-manager agent-injector --patch-file $F/injector-patch.yaml; settle
    measure "same file, after another tool patched the Deployment" "kubectl $verb -f base.yaml" k $verb -f $F/base.yaml

    newns "restarted-$verb"; quiet k apply -f $F/base.yaml; settle
    quiet k rollout restart deploy/orders-api; settle
    measure "same file, after kubectl rollout restart" "kubectl $verb -f base.yaml" k $verb -f $F/base.yaml

    newns "scaled-$verb"; quiet k apply -f $F/no-replicas.yaml; settle
    quiet k scale deploy/orders-api --replicas=3; settle
    measure "file without replicas, after kubectl scale --replicas=3" "kubectl $verb -f no-replicas.yaml" k $verb -f $F/no-replicas.yaml

    newns "selector-$verb"; quiet k apply -f $F/base.yaml; settle
    measure "changed selector" "kubectl $verb -f new-selector.yaml" k $verb -f $F/new-selector.yaml

    # A file saved with "kubectl get -o yaml" carries the resourceVersion of that moment.
    newns "saved-$verb"; quiet k apply -f $F/base.yaml; settle
    k get deploy orders-api -o yaml | sed 's/busybox:1.36.1/busybox:1.37.0/g' > "/tmp/saved-$verb.yaml"
    quiet k annotate deploy orders-api somebody=else
    measure "file saved from the cluster, object changed since" "kubectl $verb -f saved.yaml" k $verb -f "/tmp/saved-$verb.yaml"

    # Not there yet: no Deployment to measure, so only kubectl's answer.
    newns "missing-$verb"
    local said rc; said=$(k $verb -f $F/base.yaml 2>&1); rc=$?
    printf '%s\t%s\t%s\t%s\t%s\t0\t-\t-\t-\t-\t-\t-\t-\t-\n' "$V" "Deployment doesn't exist" "kubectl $verb -f base.yaml" "$rc" "$(printf '%s' "$said" | tr '\n\t' '  ')" | tee -a "$OUT/results.tsv"
  done

  newns selector-force; quiet k apply -f $F/base.yaml; settle
  measure "changed selector" "kubectl replace --force -f new-selector.yaml" k replace --force -f $F/new-selector.yaml

  # What a replace does to the next apply: take EXTRA out of the file and apply.
  newns drop-control; quiet k apply -f $F/extra-env.yaml; settle
  measure "EXTRA taken out of the file (applied before)" "kubectl apply -f base.yaml" k apply -f $F/base.yaml
  newns drop-after-replace; quiet k apply -f $F/extra-env.yaml; settle; quiet k replace -f $F/extra-env.yaml; settle
  measure "EXTRA taken out of the file (replaced before)" "kubectl apply -f base.yaml" k apply -f $F/base.yaml
  newns drop-after-save; quiet k apply -f $F/extra-env.yaml; settle; quiet k replace --save-config -f $F/extra-env.yaml; settle
  measure "EXTRA taken out of the file (replaced with --save-config before)" "kubectl apply -f base.yaml" k apply -f $F/base.yaml

  # How many pods stay ready while the new ones start.
  local how
  for how in "apply" "replace" "replace --force"; do
    newns "ready-$(echo "$how" | tr -d ' ')"; quiet k apply -f $F/slow-start.yaml; settle
    local uid revs revs2 undo W ev="/tmp/ev-$NS.json"
    uid=$(d .metadata.uid); revs=$(k rollout history deploy/orders-api | grep -cE '^[0-9]')
    k get pods --watch --output-watch-events -o json 2>/dev/null | jq --unbuffered -c '{t:now, type, n:.object.metadata.name, r:(.object.metadata.deletionTimestamp==null and ([.object.status.conditions[]?|select(.type=="Ready" and .status=="True")]|length)>0)}' > "$ev" & W=$!
    sleep 4
    # shellcheck disable=SC2086
    quiet k $how -f $F/slow-start-new-image.yaml; settle; sleep 2
    pkill -f -- "-n $NS get pods --watch"; wait $W 2>/dev/null
    jq -s -r --arg v "$V" --arg h "kubectl $how" 'reduce .[] as $e ({s:{},seen:false,min:99,z:null,zero:0};
        .s[$e.n]=($e.r and $e.type!="DELETED") | ([.s[]|select(.)]|length) as $c
        | (if $c>=3 then .seen=true else . end)
        | if .seen then (if $c<.min then .min=$c else . end)
            | (if $c==0 and .z==null then .z=$e.t elif $c>0 and .z!=null then .zero+=($e.t-.z)|.z=null else . end) else . end)
        | [$v,$h,.min,(.zero*10|round/10)]|@tsv' "$ev" > /tmp/r.tsv
    cut -f1,2,4 /tmp/r.tsv >> "$OUT/times.tsv"
    revs2=$(k rollout history deploy/orders-api | grep -cE '^[0-9]')
    undo=$(k rollout undo deploy/orders-api 2>&1 | tr '\n\t' '  ')
    printf '%s\t%s\t%s\t%s\t%s\n' "$(cut -f1-3 /tmp/r.tsv)" "$([ "$uid" = "$(d .metadata.uid)" ] && echo yes || echo no)" "$revs" "$revs2" "$undo" | tee -a "$OUT/ready.tsv"
  done
}

run_on() { # <kubernetes version> <kubectl version> <node image>
  V=$1; KC="$PWD/bin/kubectl-$2"
  echo; echo "== Kubernetes $V, kubectl $2, started $(date -u +%FT%TZ)"
  bin/kind create cluster --name replace-lab --image "$3" --wait 180s 2>&1 | tail -3 || true
  "$KC" version | sed 's/^/   /'
  cases
  echo "   ended $(date -u +%FT%TZ)"
  bin/kind delete cluster --name replace-lab
}
run_on v1.34.0 v1.34.1 kindest/node:v1.34.0
bin/kind build node-image --type release v1.38.0 --image local/node:v1.38.0 2>&1 | tail -2
run_on v1.38.0 v1.38.0 local/node:v1.38.0

rows=$(($(wc -l < "$OUT/results.tsv") - 1)); r2=$(($(wc -l < "$OUT/ready.tsv") - 1))
echo; echo "== rows: $rows of 40, ready rows: $r2 of 6, failed checks: $FAILED"
[ "$rows" = 40 ] && [ "$r2" = 6 ] && [ "$FAILED" = 0 ]
