#!/usr/bin/env bash
# Does `argocd app wait --health` fail on a normal rollout of a Deployment with a CPU HPA? Counted per Argo CD version.
#
# For each config: install Argo CD (core mode, no UI login), create an Application from app/ (or app-minready/), wait
# until it is Healthy, then do ROLLOUTS image changes. Each rollout: patch the image, `argocd app sync --async`, then
# `argocd app wait --health --timeout 240`. A watcher records app and HPA health every 2 s.
# Run against the current kubectl context (check.sh makes a kind cluster with metrics-server).
# Output: evidence dir (run.log, results.tsv, timeline-<config>.tsv)
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
ROLLOUTS=${ROLLOUTS:-3}
REPO=${REPO:-https://github.com/Abhimanyu9988/showmerit}
REVISION=${REVISION:-main}
LABPATH=labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded
CONFIGS=${CONFIGS:-"v3.4.16:app v3.5.10:app v3.6.4:app v3.6.4:app-minready"}
mkdir -p "$OUT" bin
exec > >(tee "$OUT/run.log") 2>&1
TAGS=(1.28.0-alpine 1.27.5-alpine)

echo "== versions"
kubectl version 2>&1 | sed 's/^/   /'
echo "   metrics-server: $(kubectl -n kube-system get deploy metrics-server -o jsonpath='{.spec.template.spec.containers[0].image}')"
echo "   app source: $REPO @ $REVISION, rollouts per config: $ROLLOUTS"
echo "   started $(date -u +%FT%TZ)"
printf 'config\targo_cd\tapp_path\trollout\timage\twait_exit\twait_seconds\twait_said\tapp_degraded_samples\twatcher_samples\thpa_scalingactive_false_reason\thpa_scalingactive_false_samples\n' > "$OUT/results.tsv"

watch_loop() {  # file: t app_health ScalingActive/reason deployment_ready
  while :; do
    local app hpa sa
    app=$(kubectl -n argocd get application web -o json 2>/dev/null)
    hpa=$(kubectl -n web get hpa web -o json 2>/dev/null)
    printf '%s\t%s\t%s\t%s\n' "$(date -u +%s.%N | cut -c1-14)" \
      "$(echo "$app" | jq -r '.status.health.status // "?"')" \
      "$(echo "$hpa" | jq -r '[.status.conditions[]? | select(.type=="ScalingActive") | "\(.status)/\(.reason)"] | first // "?"')" \
      "$(kubectl -n web get deploy web -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null)"
    sleep 2
  done >> "$1"
}

install_argocd() {  # version
  kubectl create namespace argocd >/dev/null
  kubectl apply -n argocd --server-side --force-conflicts -f "https://raw.githubusercontent.com/argoproj/argo-cd/$1/manifests/core-install.yaml" >/dev/null || return 1
  for d in argocd-repo-server argocd-redis; do kubectl -n argocd rollout status deploy/$d --timeout=300s >/dev/null || return 1; done
  kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s >/dev/null || return 1
  [ -x "bin/argocd-$1" ] || curl -fsSL -o "bin/argocd-$1" "https://github.com/argoproj/argo-cd/releases/download/$1/argocd-linux-amd64" || return 1
  chmod +x "bin/argocd-$1"
}

uninstall_argocd() {
  kubectl -n argocd delete application web --ignore-not-found --wait=true --timeout=120s >/dev/null 2>&1
  kubectl delete namespace web argocd --ignore-not-found --wait=true --timeout=300s >/dev/null 2>&1
  kubectl wait --for=delete namespace/web namespace/argocd --timeout=300s >/dev/null 2>&1
  kubectl delete crd applications.argoproj.io applicationsets.argoproj.io appprojects.argoproj.io --ignore-not-found >/dev/null 2>&1
}

kubectl config set-context --current --namespace=argocd >/dev/null
for cfg in $CONFIGS; do
  ver=${cfg%%:*}; path=${cfg#*:}; name="$ver-$path"
  echo
  echo "== CONFIG $name: Argo CD $ver, app from $LABPATH/$path"
  uninstall_argocd
  install_argocd "$ver" || { echo "CHECK FAILED: Argo CD $ver didn't install"; exit 1; }
  ARGOCD="bin/argocd-$ver"
  echo "   $("$ARGOCD" version --client --short 2>/dev/null | head -1)"
  kubectl apply -f - >/dev/null <<YAML
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata: { name: web, namespace: argocd }
spec:
  project: default
  source:
    repoURL: $REPO
    targetRevision: $REVISION
    path: $LABPATH/$path
  destination: { server: https://kubernetes.default.svc, namespace: web }
  syncPolicy:
    syncOptions: [CreateNamespace=true]
YAML
  "$ARGOCD" app sync web --core --timeout 300 >/dev/null 2>&1
  said=$("$ARGOCD" app wait web --core --health --timeout 300 2>&1 | tail -1); echo "   first sync: $said"
  { echo "== argocd app get after the first sync ($name)"; "$ARGOCD" app get web --core 2>&1
    echo; echo "== Application status.sync, status.health, status.conditions"
    kubectl -n argocd get application web -o json | jq '{sync: .status.sync, health: .status.health, conditions: .status.conditions}'; } > "$OUT/first-sync-$name.txt" 2>&1
  # let metrics-server report the first pod, so the HPA starts healthy
  for _ in $(seq 1 60); do kubectl -n web get hpa web -o json | jq -e '.status.currentMetrics[0].resource.current.averageUtilization != null' >/dev/null 2>&1 && break; sleep 3; done
  echo "   HPA before rollouts: $(kubectl -n web get hpa web -o jsonpath='{range .status.conditions[*]}{.type}={.status}/{.reason} {end}')"
  TL="$OUT/timeline-$name.tsv"; printf 't\tapp_health\thpa_scalingactive\tdeploy_ready\n' > "$TL"
  watch_loop "$TL" & WPID=$!
  sleep 10
  for i in $(seq 1 "$ROLLOUTS"); do
    tag=${TAGS[$(( (i - 1) % 2 ))]}
    kubectl -n argocd patch application web --type merge -p "{\"spec\":{\"source\":{\"kustomize\":{\"images\":[\"web=nginx:$tag\"]}}}}" >/dev/null
    t0=$(date -u +%s.%N | cut -c1-14)
    "$ARGOCD" app sync web --core --async >/dev/null 2>&1
    t0iso=$(date -u -d "@${t0%.*}" +%FT%TZ)
    for _ in $(seq 1 60); do
      op=$(kubectl -n argocd get application web -o json | jq -r --arg t "$t0iso" '.status.operationState | select(.startedAt >= $t) | .phase // empty')
      [ "$op" = Succeeded ] && break; sleep 1
    done
    # don't let argocd app wait read the Healthy status from before the rollout: wait until Argo CD has seen it start
    for _ in $(seq 1 30); do
      h=$(kubectl -n argocd get application web -o jsonpath='{.status.health.status}')
      [ "$h" != Healthy ] && break; sleep 1
    done
    said=$("$ARGOCD" app wait web --core --health --timeout 240 2>&1); rc=$?
    t1=$(date -u +%s.%N | cut -c1-14)
    said=$(echo "$said" | grep -v '^$' | tail -1 | tr '\t' ' ')
    sleep 75   # stay past the rollout so the watcher sees the whole HPA window
    stats=$(awk -F'\t' -v a="$t0" -v b="$(date -u +%s)" 'NR>1 && $1>=a && $1<=b {n++; if($2=="Degraded")ad++; if($3 ~ /^False/){sf++; if(!r) r=$3}} END {printf "%d\t%d\t%s\t%d", ad, n, (r?r:"-"), sf}' "$TL")
    IFS=$'\t' read -r ad n reason sf <<< "$stats"
    secs=$(python3 -c "print(f'{$t1-$t0:.1f}')")
    echo "   rollout $i -> nginx:$tag | argocd app wait exit $rc after ${secs}s: $said"
    echo "     watcher ($n samples, every 2 s): app Degraded in $ad, HPA ScalingActive=False in $sf (first: $reason)"
    printf '%s\t%s\t%s\t%s\tnginx:%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$ver" "$path" "$i" "$tag" "$rc" "$secs" "$said" "$ad" "$n" "$reason" "$sf" >> "$OUT/results.tsv"
    # wait until healthy again before the next rollout
    "$ARGOCD" app wait web --core --health --timeout 240 >/dev/null 2>&1
  done
  kill $WPID 2>/dev/null; wait $WPID 2>/dev/null
done
uninstall_argocd

echo
echo "== SUMMARY (per config: rollouts where argocd app wait failed, and where the HPA went Degraded)"
python3 - "$OUT/results.tsv" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
by = {}
for r in rows:
    by.setdefault(r["config"], []).append(r)
for cfg, rs in by.items():
    fails = sum(r["wait_exit"] != "0" for r in rs)
    deg = sum(int(r["app_degraded_samples"]) > 0 for r in rs)
    sa = sum(int(r["hpa_scalingactive_false_samples"]) > 0 for r in rs)
    print(f"   {cfg:<22} app wait failed {fails} of {len(rs)} | app Degraded during {deg} of {len(rs)} | HPA ScalingActive=False during {sa} of {len(rs)}")
len(rows) == len(by) * int(rows and max(int(r["rollout"]) for r in rows)) or print("WARN: missing rollouts")
PY
echo
echo "== done $(date -u +%FT%TZ)"
