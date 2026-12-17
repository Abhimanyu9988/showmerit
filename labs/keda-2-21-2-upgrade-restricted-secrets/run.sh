#!/usr/bin/env bash
# One mode of the lab. Called by check.sh with MODE=default or MODE=restricted and OUT set.
set -euo pipefail
OLD=${OLD:-2.21.0}; NEW=${NEW:-2.21.2}
R="$OUT/results.tsv"
[ -s "$R" ] || printf 'mode\tstep\tapp\tready\tmetric_value\treplicas\n' > "$R"
say() { echo; echo "== [$MODE] $*"; }
set_metric() { kubectl -n metrics exec deploy/metrics -- sh -c "echo $1 > /tmp/value"; echo "metric is now $1"; }

flags=(); [ "$MODE" = restricted ] && flags=(--set permissions.operator.restrict.secret=true)
keda() {
  helm upgrade --install keda kedacore/keda --version "$1" -n keda --create-namespace ${flags[@]+"${flags[@]}"} --wait --timeout 5m >/dev/null 2>&1
  kubectl -n keda get deploy keda-operator -o json | jq -r '.spec.template.spec.containers[0] | "operator image: \(.image)\nKEDA_RESTRICT_SECRET_ACCESS=\((.env[]|select(.name=="KEDA_RESTRICT_SECRET_ACCESS")|.value)//"")"'
}

say "versions"
kubectl version -o json | jq -r '"kubernetes \(.serverVersion.gitVersion)"'; helm version --short

say "1. A small web server with the metric. It answers only with the right API key."
kubectl apply -f metrics.yaml >/dev/null
kubectl -n metrics rollout status deploy/metrics --timeout=180s
set_metric 30

say "2. KEDA $OLD"
keda "$OLD"

say "3. Three apps, same metric, same key. Only the place of the key differs."
# app-own:     TriggerAuthentication and Secret both in the app's namespace (what our article does)
# app-shared:  TriggerAuthentication in the app's namespace, Secret only in the keda namespace
# app-cluster: ClusterTriggerAuthentication, Secret in the keda namespace
kubectl -n keda create secret generic shared-key --from-literal=apiKey=lab-key >/dev/null
APPS="app-own app-shared app-cluster"
for a in $APPS; do
  kubectl create ns "$a" >/dev/null
  kubectl -n "$a" create deployment web --image=registry.k8s.io/pause:3.10 >/dev/null
done
kubectl -n app-own create secret generic own-key --from-literal=apiKey=lab-key >/dev/null
kubectl apply -f auth.yaml
for a in $APPS; do
  kind=TriggerAuthentication; [ "$a" = app-cluster ] && kind=ClusterTriggerAuthentication
  sed "s/__KIND__/$kind/" scaledobject.yaml | kubectl -n "$a" apply -f - 2>/dev/null
done

ready() { kubectl -n "$1" get scaledobject web -o json | jq -r '[.status.conditions[]?|select(.type=="Ready")][0] | "\(.status)/\(.reason)"'; }
metric() { kubectl -n "$1" get hpa keda-hpa-web -o json 2>/dev/null | jq -r '.status.currentMetrics[0].external.current | (.averageValue // .value) // "none"' 2>/dev/null || true; }
reps() { kubectl -n "$1" get deploy web -o jsonpath='{.spec.replicas}'; }
row() { for a in $APPS; do local m; m=$(metric "$a"); printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$MODE" "$1" "$a" "$(ready "$a")" "${m:-none}" "$(reps "$a")" | tee -a "$R"; done; }
watch_for() { # seconds, label: a line every 15 s, so slow changes can't be missed
  local t0; t0=$(date +%s)
  while [ $(( $(date +%s) - t0 )) -lt "$1" ]; do
    printf 't+%03ds' "$(( $(date +%s) - t0 ))"; for a in $APPS; do printf '  %s=%s,%s' "$a" "$(ready "$a")" "$(reps "$a")"; done; echo; sleep 15
  done; }
errors() { # the two scale_handler errors per app, counted; the repeats of the same text are left out
  kubectl -n keda logs deploy/keda-operator --since="$1" 2>/dev/null | grep -F scale_handler | grep -iE 'secret|auth' \
    | sed -E 's/^[0-9TZ:.+-]+[[:space:]]+//; s/\\n.*//' | cut -c1-420 | sort | uniq -c | sort -rn | awk 'NR<=6' || true; }

events() { kubectl -n "$1" get events --field-selector involvedObject.kind=ScaledObject -o json | jq -r '.items[]|"\(.type) \(.reason): \(.message|split("\n")[0])"' | sort | uniq -c | cut -c1-300; }

watch_for 120
row "1 $OLD, metric 30"
echo "-- operator log, secret lines"; errors 3m
for a in $APPS; do echo "-- events $a"; events "$a"; done

say "4. Upgrade to $NEW, nothing else changes"
keda "$NEW"
watch_for 120
row "2 $NEW, metric 30"
echo "-- operator log, secret lines"; errors 2m

say "5. The metric goes up: 30 to 60, so a working app goes from 3 to 6 replicas"
set_metric 60
watch_for 120
row "3 $NEW, metric 60"
echo "-- operator log, secret lines"; errors 2m
for a in $APPS; do echo "-- events $a"; events "$a"; echo "-- hpa conditions $a"; kubectl -n "$a" get hpa keda-hpa-web -o json 2>/dev/null | jq -r '.status.conditions[]?|"\(.type)=\(.status) \(.reason): \(.message)"' | cut -c1-400 || true; done

if [ "$MODE" = restricted ]; then
  say "6. The fix from the release notes: app-shared uses the ClusterTriggerAuthentication"
  sed "s/__KIND__/ClusterTriggerAuthentication/" scaledobject.yaml | kubectl -n app-shared apply -f - 2>/dev/null
  watch_for 120
  row "4 fixed, metric 60"
fi
