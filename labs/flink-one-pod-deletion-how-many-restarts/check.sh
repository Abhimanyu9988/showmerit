#!/usr/bin/env bash
# How many restarts does Flink count when ONE TaskManager pod is deleted, and why? Same Flink settings and job as the
# lab in ../count-flink-restarts-in-splunk-with-opentelemetry-3-pod, on a throwaway kind cluster. No cloud, no Splunk.
# Each arm: a fresh session cluster, the StateMachine job, KILLS deletions, 30 s of quiet after each recovery.
# ARMS is a list of name|image|restart delay|receiver(0/1)|extra JobManager setting|how the TaskManager goes away:
#   delete    kubectl delete pod: the process gets SIGTERM and can tell the JobManager goodbye
#   killpod   kill -9 on the process, then the pod is deleted: no goodbye, the replacement is a new pod (a lost node)
#   oom       kill -9 only: no goodbye, the container restarts in the same pod (an out-of-memory kill)
set -euo pipefail
cd "$(dirname "$0")"
SRC=../count-flink-restarts-in-splunk-with-opentelemetry-3-pod/k8s
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
KILLS=${KILLS:-3}
OTEL=otel/opentelemetry-collector-contrib:0.167.0
F1=flink:1.20-java17; F2=flink:java17   # the second is the newest release on the day of the run
ARMS=${ARMS:-"f1-delete|$F1|5 s|1||delete
f1-killpod|$F1|5 s|1||killpod
f1-oom|$F1|5 s|1||oom
f1-killpod-heartbeat-2s|$F1|5 s|1|heartbeat.interval: 2000|killpod
f1-killpod-delay-20s|$F1|20 s|1||killpod
f2-delete|$F2|5 s|1||delete
f2-killpod|$F2|5 s|1||killpod"}
CLUSTER=flink-restarts; API=http://localhost:18081; PF=
cleanup() { [ -n "$PF" ] && kill "$PF" 2>/dev/null; kind delete cluster --name $CLUSTER >/dev/null 2>&1 || true; }
trap cleanup EXIT; cleanup
kind create cluster --name $CLUSTER --wait 120s >/dev/null 2>&1
NODE=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')
{ kind version; kubectl version -o json | jq -r '"server " + .serverVersion.gitVersion'; nproc; free -g | sed -n 2p; } | tee "$OUT/versions.txt"
for i in $(echo "$ARMS" | cut -d'|' -f2 | sort -u) "$OTEL"; do
  docker pull -q "$i" >/dev/null; echo "$i $(docker image inspect "$i" --format '{{index .RepoDigests 0}}')" | tee -a "$OUT/versions.txt"
  docker save "$i" | docker exec -i $CLUSTER-control-plane ctr -n k8s.io images import - >/dev/null
done
get() { curl -fsS --max-time 5 "$API$1" 2>/dev/null; }
field() { get "/jobs/$JID/metrics?get=numRestarts" | jq -r '.[0].value // "na"' || echo na; }
recovered() { get "/jobs/$JID" | jq -e '.state=="RUNNING" and ([.vertices[].status]|all(.=="RUNNING"))' >/dev/null; }
ckpt() {   # id of the newest completed checkpoint; asks again until Flink answers, because an empty answer would end a wait too soon
  local v; while :; do v=$(get "/jobs/$JID/checkpoints" | jq -r '.latest.completed.id // 0' 2>/dev/null) || v=; [[ $v =~ ^[0-9]+$ ]] && { echo "$v"; return; }; sleep 0.5; done
}

run_arm() {
  local name=$1 image=$2 delay=$3 receiver=$4 extra=$5 mode=$6 d="$OUT/$1" n before c0 k i pod
  mkdir -p "$d"
  kubectl delete ns demo --ignore-not-found --wait=true >/dev/null 2>&1
  sed -e "s/APP_NODE/$NODE/" -e "s#flink:1.20-java17#$image#" -e "s/fixed-delay.delay: 5 s/fixed-delay.delay: $delay/" \
      -e "s/^\( *\)execution.checkpointing.interval: 5 s/&\n\1web.exception-history-size: 200${extra:+\n\1$extra}/" "$SRC/10-app.yaml" > "$d/app.yaml"
  kubectl apply -f "$d/app.yaml" >/dev/null
  kubectl -n demo wait deploy --all --for=condition=Available --timeout=180s >/dev/null
  kubectl -n demo port-forward svc/flink-jobmanager 18081:8081 >/dev/null 2>&1 & PF=$!
  for i in $(seq 1 60); do [ "$(get /overview | jq -r '."slots-total"' 2>/dev/null)" = 2 ] && break; sleep 2; done
  get /config | jq -r '"flink " + ."flink-version"' | tee "$d/flink-version.txt"
  kubectl -n demo exec deploy/flink-jobmanager -- flink run -d -p 2 /opt/flink/examples/streaming/StateMachineExample.jar >"$d/submit.log" 2>&1 || { cat "$d/submit.log"; return 1; }
  JID=$(get /jobs | jq -r '.jobs[0].id')
  get /jobmanager/config | jq -r '.[]|select(.key|test("restart-strategy|exception-history|checkpointing.interval|heartbeat|slot"))|"\(.key)=\(.value)"' > "$d/config.txt"
  get "/jobs/$JID/checkpoints/config" | jq -r '"checkpoint interval the job really uses (REST /jobs/<id>/checkpoints/config), ms: \(.interval)"' | tee -a "$d/config.txt"
  for i in $(seq 1 60); do recovered && [ "$(ckpt)" -ge 2 ] && break; sleep 2; done
  if [ "$receiver" = 1 ]; then
    sed -e "s/APP_NODE/$NODE/" -e "s/LAB_ENV/kind/g" -e "s#otel/opentelemetry-collector-contrib:0.165.0#$OTEL#" -e 's/exporters: \[otlphttp\]/exporters: [debug]/' \
        -e 's/^\( *\)otlphttp:/\1debug:/' -e 's/^\( *\)endpoint: http:\/\/${env:HOST_IP}:4318/\1verbosity: detailed/' "$SRC/30-collector.yaml" > "$d/collector.yaml"
    kubectl apply -f "$d/collector.yaml" >/dev/null; kubectl -n demo rollout status deploy/flink-otel --timeout=120s >/dev/null
  fi
  sleep 30
  ( while :; do t=$(date +%s.%1N); echo "$t $(get "/jobs/$JID" | jq -r '.state + " " + ([.vertices[]|select(.status=="RUNNING")]|length|tostring) + "/" + (.vertices|length|tostring)' || echo "unreachable -") $(get "/jobs/$JID/checkpoints" | jq -r '.counts.completed') $(field) $(get /taskmanagers | jq -r '.taskmanagers|length')"; sleep 1; done > "$d/rest.log" 2>/dev/null ) & local W=$!
  kubectl -n demo get pods -l app=flink-taskmanager -w --output-watch-events -o json 2>/dev/null | jq -c --unbuffered '{at:(now*10|floor/10),type,pod:.object.metadata.name,ip:.object.status.podIP,deleting:(.object.metadata.deletionTimestamp!=null),phase:.object.status.phase,started:.object.status.containerStatuses[0].state.running.startedAt,ended:.object.status.containerStatuses[0].state.terminated.finishedAt,exit:.object.status.containerStatuses[0].state.terminated.exitCode}' > "$d/pods.jsonl" & local PW=$!
  echo -e "deletion\tat\tpod\trestarts_before" > "$d/kills.tsv"
  for k in $(seq 1 "$KILLS"); do
    before=na; until [[ $before =~ ^[0-9]+$ ]]; do before=$(field); done
    pod=$(kubectl -n demo get pods -l app=flink-taskmanager --field-selector=status.phase=Running -o json | jq -r '[.items[]|select(.metadata.deletionTimestamp==null)][0].metadata.name')
    echo -e "$k\t$(date +%s.%3N)\t$pod\t$before" >> "$d/kills.tsv"
    [ "$mode" = delete ] || docker exec $CLUSTER-control-plane sh -c 'kill -9 $(pgrep -f "[T]askManagerRunner")'
    [ "$mode" = oom ] || kubectl -n demo delete pod "$pod" --wait=false >/dev/null
    sleep 6; c0=$(ckpt)   # Flink's REST answers can be 3 s old; by now this is the last checkpoint from before the deletion
    for i in $(seq 1 90); do sleep 2; recovered && [ "$(ckpt)" -gt "$(( c0 + 1 ))" ] && break; done
    sleep 30
  done
  echo -e "end\t$(date +%s.%3N)\t-\t$(field)" >> "$d/kills.tsv"
  get "/jobs/$JID/exceptions?maxExceptions=200" > "$d/exceptions.json"
  kubectl -n demo logs deploy/flink-jobmanager --tail=-1 > "$d/jobmanager.log" 2>&1
  [ "$receiver" = 1 ] && kubectl -n demo logs deploy/flink-otel --tail=-1 > "$d/otel.log" 2>&1
  kill $W $PW $PF 2>/dev/null || true; PF=
}
while IFS='|' read -r name image delay receiver extra mode; do
  [ -n "$name" ] || continue
  echo "== $name"; run_arm "$name" "$image" "$delay" "$receiver" "$extra" "$mode" < /dev/null
  python3 analyze.py "$OUT/$name" | tee "$OUT/$name-timeline.txt"
  cat "$OUT/$name/config.txt" "$OUT/$name/kills.tsv" > "$OUT/$name-settings-and-kills.txt"
  for f in rest receiver; do [ ! -f "$OUT/$name/$f.tsv" ] || cp "$OUT/$name/$f.tsv" "$OUT/$name-$f.tsv"; done
done <<< "$ARMS"
python3 analyze.py --summary "$OUT" | tee "$OUT/summary.tsv"
