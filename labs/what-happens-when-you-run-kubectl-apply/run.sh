#!/usr/bin/env bash
# What really happens when you run kubectl apply: watch one apply, then switch off one part of Kubernetes at a time.
# Needs the kind cluster "apply-story" (check.sh makes it). Evidence goes to $OUT.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
NS=demo; NODE=apply-story-control-plane; M=/etc/kubernetes/manifests
k() { kubectl -n $NS "$@"; }
on_node() { docker exec "$NODE" "$@"; }
R="$OUT/results.tsv"; printf 'check\tresult\n' > "$R"
rec() { printf '%s\t%s\n' "$1" "$2" | tee -a "$R"; }
reqs() { grep -oE 'verb="[A-Z]+" url="[^"]+" status="[^"]*" milliseconds=[0-9]+' "$1" | sed -E 's#url="https://[^/]+#url="#'; }
writes() { reqs "$1" | grep -E 'verb="(POST|PATCH|PUT)"' | grep -oE 'verb="[A-Z]+"' | tr -d '"' | cut -d= -f2 | paste -sd, | sed 's/^$/none/'; }
counts() { # app -> deployments/replicasets/pods, pods with a node, pods running
  local d r p b x
  d=$(k get deploy "$1" --no-headers 2>/dev/null | grep -c .); r=$(k get rs -l app="$1" --no-headers 2>/dev/null | grep -c .)
  p=$(k get pods -l app="$1" -o json | jq '.items|length'); b=$(k get pods -l app="$1" -o json | jq '[.items[]|select(.spec.nodeName)]|length')
  x=$(k get pods -l app="$1" -o json | jq '[.items[]|select(.status.phase=="Running")]|length')
  echo "deployments=$d replicasets=$r pods=$p pods_with_node=$b pods_running=$x"; }
off() { on_node mv $M/$1.yaml /etc/kubernetes/$1.off; for _ in $(seq 60); do [ -z "$(on_node crictl ps --name "$1" -q)" ] && break; sleep 1; done; echo "   $1 containers running: $(on_node crictl ps --name "$1" -q | grep -c .)"; }
back() { on_node mv /etc/kubernetes/$1.off $M/$1.yaml; for _ in $(seq 90); do [ -n "$(on_node crictl ps --name "$1" -q)" ] && break; sleep 1; done; }
ms() { date +%s%3N; }

echo "== versions"; kubectl version; kind version; date -u +%FT%TZ
kubectl create ns $NS >/dev/null
for _ in $(seq 60); do kubectl -n $NS get sa default >/dev/null 2>&1 && break; sleep 1; done

echo; echo "== 1. ONE APPLY, EVERYTHING ON"; cat k8s/hello.yaml
python3 watch.py $NS hello "$OUT/timeline-hello.txt" 60 & W=$!; sleep 3
s=$(ms); said=$(k apply -f k8s/hello.yaml -v=6 2> "$OUT/apply1-v6.txt"); e=$(ms)
echo "apply_start_epoch_ms=$s apply_end_epoch_ms=$e" >> "$OUT/apply1-times.txt"
echo "   kubectl said: $said ($((e-s)) ms)"; k get deploy,rs,pods
echo "   requests:"; reqs "$OUT/apply1-v6.txt" | sed 's/^/     /'
k rollout status deploy/hello --timeout=180s; r=$(ms); echo "   all 3 ready after $((r-s)) ms" | tee -a "$OUT/apply1-times.txt"
rec first_apply_said "$said"; rec first_apply_writes "$(writes "$OUT/apply1-v6.txt")"; rec first_apply_after "$(counts hello)"
wait $W; echo "   timeline:"; sed 's/^/     /' "$OUT/timeline-hello.txt"
echo; echo "   events:"; k get events --sort-by=.metadata.creationTimestamp -o custom-columns=TIME:.metadata.creationTimestamp,FROM:.source.component,REPORTER:.reportingComponent,REASON:.reason,OBJ:.involvedObject.name,MSG:.message | tee "$OUT/events-hello.txt"

echo; echo "== 2. WHAT GOT STORED"
k get deploy hello -o yaml --show-managed-fields > "$OUT/stored-hello.yaml"
kubectl create --dry-run=client -f k8s/hello.yaml -o json | jq '[.spec|paths(scalars)]|length' > /tmp/sent
k get deploy hello -o json | jq '[.spec|paths(scalars)]|length' > /tmp/kept
rec spec_values_in_file "$(cat /tmp/sent)"; rec spec_values_stored "$(cat /tmp/kept)"
echo "   values Kubernetes filled in:"; comm -13 <(kubectl create --dry-run=client -f k8s/hello.yaml -o json | jq -r '.spec|paths(scalars)|map(tostring)|join(".")' | sort) <(k get deploy hello -o json | jq -r '.spec|paths(scalars)|map(tostring)|join(".")' | sort) | tee "$OUT/filled-in.txt" | sed 's/^/     /'
rec managers "$(k get deploy hello -o json --show-managed-fields | jq -r '[.metadata.managedFields[].manager]|unique|join(",")')"
rec last_applied_annotation "$(k get deploy hello -o json | jq -r '.metadata.annotations|has("kubectl.kubernetes.io/last-applied-configuration")')"
E1="kubectl -n kube-system exec etcd-$NODE -- etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key"
$E1 get /registry --prefix --keys-only | grep -E '/demo/hello' | grep -v /events/ | tee "$OUT/etcd-keys.txt"
rec etcd_records "$(grep -oE 'registry/[a-z]+' "$OUT/etcd-keys.txt" | sort | uniq -c | awk '{print $2"="$1}' | paste -sd' ')"
echo "   who owns whom:"; k get rs,pods -l app=hello -o json | jq -r '.items[]|"\(.kind) owned by \(.metadata.ownerReferences[0].kind)"' | sort | uniq -c | tee "$OUT/owners.txt"

echo; echo "== 3. SAME FILE AGAIN"
before=$(k get pods -l app=hello -o name | sort)
said=$(k apply -f k8s/hello.yaml -v=6 2> "$OUT/apply2-v6.txt"); sleep 10; echo "   kubectl said: $said"; reqs "$OUT/apply2-v6.txt" | sed 's/^/     /'
rec second_apply_said "$said"; rec second_apply_writes "$(writes "$OUT/apply2-v6.txt")"
rec second_apply_pods_replaced "$(comm -23 <(echo "$before") <(k get pods -l app=hello -o name | sort) | grep -c .)"

echo; echo "== 4. CHANGE ONE LINE (image 1.28 to 1.29)"; diff k8s/hello.yaml k8s/hello-v2.yaml
python3 watch.py $NS hello "$OUT/timeline-change.txt" 60 & W=$!; sleep 3
said=$(k apply -f k8s/hello-v2.yaml -v=8 2> "$OUT/apply3-v8.txt"); echo "   kubectl said: $said"
grep -iE 'Request Body' "$OUT/apply3-v8.txt" | cut -c1-1500 | sed 's/^/     /'; reqs "$OUT/apply3-v8.txt" | sed 's/^/     /'
k rollout status deploy/hello --timeout=180s; wait $W; sed 's/^/     /' "$OUT/timeline-change.txt"
rec change_said "$said"; rec change_writes "$(grep -oE 'verb="(POST|PATCH|PUT)"' "$OUT/apply3-v8.txt" | sort -u | cut -d'"' -f2 | paste -sd, | sed 's/^$/none/')"
rec change_pods_replaced "$(comm -23 <(echo "$before") <(k get pods -l app=hello -o name | sort) | grep -c .)"; k get rs -l app=hello
rec change_replicasets "$(k get rs -l app=hello -o json | jq -r '[.items[].spec.replicas]|sort|map(tostring)|join(" and ")')"

echo; echo "== 5. CONTROLLER MANAGER OFF"; off kube-controller-manager
said=$(k apply -f k8s/no-controller.yaml); echo "   kubectl said: $said"; sleep 20; k get deploy,rs,pods -l app=no-controller; k get deploy no-controller
rec controller_off_said "$said"; rec controller_off_after_20s "$(counts no-controller)"
s=$(ms); back kube-controller-manager; for _ in $(seq 120); do k get deploy no-controller -o jsonpath='{.status.readyReplicas}' | grep -q 3 && break; sleep 1; done
echo "   back on: ready after $((($(ms)-s)/1000)) s"; rec controller_back_on "$(counts no-controller)"

echo; echo "== 6. SCHEDULER OFF"; off kube-scheduler
said=$(k apply -f k8s/no-scheduler.yaml); echo "   kubectl said: $said"; sleep 20; k get deploy,rs,pods -l app=no-scheduler -o wide; k get pods -l app=no-scheduler -o wide
rec scheduler_off_said "$said"; rec scheduler_off_after_20s "$(counts no-scheduler)"
s=$(ms); back kube-scheduler; for _ in $(seq 120); do k get deploy no-scheduler -o jsonpath='{.status.readyReplicas}' | grep -q 3 && break; sleep 1; done
echo "   back on: ready after $((($(ms)-s)/1000)) s"; rec scheduler_back_on "$(counts no-scheduler)"

echo; echo "== 7. KUBELET OFF"; on_node systemctl stop kubelet; echo "   kubelet is $(on_node systemctl is-active kubelet)"
said=$(k apply -f k8s/no-kubelet.yaml); echo "   kubectl said: $said"; sleep 20; k get pods -l app=no-kubelet -o wide
rec kubelet_off_said "$said"; rec kubelet_off_after_20s "$(counts no-kubelet)"
s=$(ms); on_node systemctl start kubelet; for _ in $(seq 120); do k get deploy no-kubelet -o jsonpath='{.status.readyReplicas}' | grep -q 3 && break; sleep 1; done
echo "   back on: ready after $((($(ms)-s)/1000)) s"; rec kubelet_back_on "$(counts no-kubelet)"

echo; echo "== 8. DELETE ONE POD, EVERYTHING ON"
before=$(k get pods -l app=hello -o name | sort); victim=$(echo "$before" | head -1); k delete "$victim" --wait=true; k rollout status deploy/hello --timeout=120s; sleep 3
rec deleted_pod_after "$(counts hello)"; rec new_pods_made "$(comm -13 <(echo "$before") <(k get pods -l app=hello -o name | sort) | grep -c .)"; k get pods -l app=hello

echo; echo "== 9. API SERVER OFF"
ip=$(k get pods -l app=hello -o jsonpath='{.items[0].status.podIP}'); up0=$(on_node crictl ps --name '^web$' -q | sort); off kube-apiserver
said=$(k apply -f k8s/no-api.yaml 2>&1); rc=$?; echo "   kubectl said (exit $rc): $said"; sleep 10
up1=$(on_node crictl ps --name '^web$' -q | sort)
rec api_off_web_page_status "$(on_node curl -s -o /dev/null -m 5 -w '%{http_code}' "http://$ip/")"
rec api_off_exit "$rc"; rec api_off_refused "$(echo "$said" | grep -qiE 'refused|EOF|reset' && echo yes || echo no)"
rec api_off_web_containers_before "$(echo "$up0" | grep -c .)"; rec api_off_web_containers_still_running "$(comm -12 <(echo "$up0") <(echo "$up1") | grep -c .)"
back kube-apiserver; for _ in $(seq 90); do kubectl get --raw /readyz >/dev/null 2>&1 && break; sleep 1; done
rec api_back_saved_anything "$(k get deploy no-api >/dev/null 2>&1 && echo yes || echo no)"
echo; echo "== RESULTS"; cat "$R"; echo "== done $(date -u +%FT%TZ)"
