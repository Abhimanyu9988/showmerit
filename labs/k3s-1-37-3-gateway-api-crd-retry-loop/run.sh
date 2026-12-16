#!/usr/bin/env bash
# k3s v1.37.3 and its packaged gateway-api-crd chart: the retry loop after an upgrade from v1.37.2, and each way out.
# Every way out starts from a copy of the same looping cluster (its data volumes are copied while k3s is stopped).
# SCREENSHOTS=1 also saves pictures of the cluster's own Traefik dashboard. Output: $OUT (run.log, results.tsv, raw files).
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
OLD=${OLD:-v1.37.2-k3s1}; NEW=${NEW:-v1.37.3-k3s1}; FIXED=${FIXED:-v1.37.4-rc3-k3s1}
WATCH=${WATCH:-300}          # seconds to watch the loop
CALM=${CALM:-40}             # seconds to watch after a way out, and again after a restart
PORT=${PORT:-18080}; HEADLAMP=${HEADLAMP:-v0.46.0}
C=k3slab-server; NS=kube-system; CHART=gateway-api-crd
rm -rf "$OUT" work; mkdir -p "$OUT" work
exec > >(tee "$OUT/run.log") 2>&1
die() { echo "CHECK FAILED: $*"; docker logs --tail 40 $C 2>&1 | cut -c1-300; exit 1; }
K() { docker exec -i $C kubectl "$@"; }
now() { date +%s; }

# ---- the cluster: one container, three volumes ----
VOLS="data:/var/lib/rancher/k3s etc:/etc/rancher kubelet:/var/lib/kubelet"
start() { # <case> <image tag> [extra k3s server flags]
  local case=$1 tag=$2 v args=(); shift 2
  for v in $VOLS; do args+=(-v "k3slab-$case-${v%%:*}:${v#*:}"); done
  docker rm -f $C >/dev/null 2>&1
  docker run -d --name $C --hostname node1 --privileged --network k3slab --ip 172.31.99.10 --tmpfs /run --tmpfs /var/run \
    --ulimit nofile=65535:65535 -p 127.0.0.1:$PORT:80 "${args[@]}" rancher/k3s:"$tag" server "$@" >/dev/null || die "docker run $tag"
  ready
}
restart() { stop; start "$1" "$NEW"; }   # a new container on the same volumes, like a reboot (docker restart can leave old pod cgroups behind)
ready() { # the API answers and the node is Ready again (its heartbeat is newer than this start)
  local i since; since=$(docker inspect -f '{{.State.StartedAt}}' $C | cut -c1-19)
  for i in $(seq 1 120); do
    K get node node1 -o json 2>/dev/null | jq -e --arg s "$since" '.status.conditions[]|select(.type=="Ready")|.status=="True" and .lastHeartbeatTime>$s' >/dev/null && return 0
    sleep 2
  done; die "k3s isn't ready"
}
stop() { docker stop -t 60 $C >/dev/null; docker rm $C >/dev/null; }
copy() { # <from> <to>
  local v; for v in $VOLS; do v=${v%%:*}
    docker run --rm -v "k3slab-$1-$v:/from:ro" -v "k3slab-$2-$v:/to" debian:13-slim cp -a /from/. /to/ || die "copy $1 $2 $v"
  done
}
drop() { local v; docker rm -f $C >/dev/null 2>&1; for v in $VOLS; do docker volume rm "k3slab-$1-${v%%:*}" >/dev/null; done; }

# ---- what we read ----
releases() { K -n $NS get secrets -l owner=helm,name=$CHART -o json 2>/dev/null | jq -r '[.items[].metadata.labels|{v:(.version|tonumber),s:.status}]|sort_by(.v)'; }
rev() { releases | jq -r '(last.v)//0'; }
state() { releases | jq -r '(last.s)//"none"'; }
bundle() { K get crd gateways.gateway.networking.k8s.io -o json 2>/dev/null | jq -r '.metadata.annotations["gateway.networking.k8s.io/bundle-version"]' | grep . || echo no-crd; }
uid() { K get crd gateways.gateway.networking.k8s.io -o jsonpath='{.metadata.uid}' 2>/dev/null | cut -c1-8 | grep . || echo none; }
count() { K get "$1" -A -o json 2>/dev/null | jq -r '.items|length' | grep . || echo 0; }
http() { curl -s -o /dev/null -m 5 -w '%{http_code}' -H "Host: ${1:-shop.example}" http://127.0.0.1:$PORT/ || true; }
db() { docker exec $C sh -c 'cd /var/lib/rancher/k3s/server/db; echo $(($(stat -c %s state.db)/1024)) $(($(stat -c %s state.db-wal 2>/dev/null || echo 0)/1024))'; }
cpu() { docker exec $C sh -c 'grep usage_usec /sys/fs/cgroup/cpu.stat' | awk '{print $2}'; }
description() { # Helm's own words for the newest release
  K -n $NS get secrets -l owner=helm,name=$CHART -o json | jq -r '[.items[]|{v:(.metadata.labels.version|tonumber),r:.data.release}]|sort_by(.v)|last.r' \
    | base64 -d | base64 -d | gunzip | jq -r '.info.description'
}
printf 'case\tstep\trevision\tstate\tloop_revs\tloop_secs\tcrd_bundle\tcrd_uid\tgatewayclasses\tgateways\thttproutes\thttp\tspec_forceConflicts\n' > "$OUT/results.tsv"
record() { # <case> <step> [seconds to watch for a loop]
  local a b t0 secs=${3:-0}; a=$(rev); t0=$(now); [ "$secs" = 0 ] || sleep "$secs"; b=$(rev)
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$b" "$(state)" $((b-a)) $(($(now)-t0)) "$(bundle)" "$(uid)" \
    "$(count gatewayclasses)" "$(count gateways)" "$(count httproutes)" "$(http)" \
    "$(K -n $NS get helmchart $CHART -o jsonpath='{.spec.forceConflicts}' 2>/dev/null | grep . || echo -)" | tee -a "$OUT/results.tsv"
}
steady() { # ten good answers in a row from the app: Traefik is replaced or restarted at some steps
  local i ok=0; for i in $(seq 1 120); do if [ "$(http)" = 200 ]; then ok=$((ok+1)); else ok=0; fi; [ $ok = 10 ] && return 0; sleep 1; done; return 1
}
settled() { # waits for the newest release to be deployed and to stay that way for 5 s
  local i a; for i in $(seq 1 60); do [ "$(state)" = deployed ] && { a=$(rev); sleep 5; [ "$(state)$(rev)" = "deployed$a" ] && return 0; }; sleep 2; done; return 1
}
looping() { # waits until the loop has written two more failed releases. A stop in the middle of a try can leave the job
  # "Complete" with the release still failed, and then no new try starts: delete that job and k3s makes a new one
  local i a n; for n in 1 2; do
    a=$(rev); for i in $(seq 1 45); do [ "$(rev)" -ge $((a+2)) ] && [ "$(state)" = failed ] && return 0; sleep 2; done
    { echo "-- $(docker inspect -f '{{.Config.Image}}' $C), check $n: no new try for 90 s (revision $(rev), $(state))"; K -n $NS get jobs,pods -o wide | grep -E "NAME|$CHART"; } | cut -c1-200 | tee -a "$OUT/stalls.txt"
    K -n $NS delete job helm-install-$CHART | tee -a "$OUT/stalls.txt"
  done; return 1
}
joblog() { # <file>: keeps each helm pod's own output while a step runs (the job is deleted after each try)
  ( seen=" "; while :; do
      for p in $(K -n $NS get pods -l "helmcharts.helm.cattle.io/chart=$CHART" -o name 2>/dev/null); do
        case "$seen" in *" $p "*) continue ;; esac
        o=$(timeout 60 docker exec $C kubectl -n $NS logs -f "$p" 2>/dev/null | grep -E '^\+ helm (install|upgrade|uninstall)|^Error: [A-Z]|uninstalled|^Deleted|^STATUS|^REVISION')
        [ -n "$o" ] && { seen="$seen$p "; echo "# $p"; echo "$o"; }
      done; sleep 0.5
    done > "$1" ) & LOGPID=$!
}
endlog() { kill $LOGPID 2>/dev/null; wait $LOGPID 2>/dev/null; head -c 12000 "$1" > "$1.x"; mv "$1.x" "$1"; }
shoot() { # <page> <step>; a missing screenshot never fails the lab
  [ "${SCREENSHOTS:-0}" = 1 ] || return 0
  [ -x work/venv/bin/python ] || { python3 -m venv work/venv && work/venv/bin/pip install -q playwright==1.55.0 || return 0; }
  timeout 90 work/venv/bin/python screenshots.py "$1" $PORT "$OUT" "$2" 2>&1 | tail -3; return 0
}
headlamp() { # the same cluster in Headlamp, a Kubernetes web page: the failed releases and the pods that come and go
  [ "${SCREENSHOTS:-0}" = 1 ] || return 0
  docker exec $C cat /etc/rancher/k3s/k3s.yaml | sed 's/127.0.0.1/172.31.99.10/' > work/kubeconfig; chmod 644 work/kubeconfig
  docker run -d --rm --name k3slab-headlamp --network k3slab -p 127.0.0.1:14466:4466 -v "$PWD/work/kubeconfig:/kubeconfig:ro" \
    ghcr.io/headlamp-k8s/headlamp:$HEADLAMP -kubeconfig /kubeconfig >/dev/null || return 0
  sleep 8; shoot headlamp loop; docker rm -f k3slab-headlamp >/dev/null 2>&1; return 0
}
probe() { ( while :; do echo "$(date +%T) $(http)"; sleep 0.2; done > "$1" ) & PROBEPID=$!; }       # asks the app for its page about 5 times a second
endprobe() { # counts the answers, and keeps the time of each one that wasn't 200
  kill $PROBEPID; wait $PROBEPID 2>/dev/null
  { awk '{n[$2]++} END{for(c in n) print n[c]" answers were "c}' "$1"; awk 'NR==1{f=$1} {l=$1} END{print "from "f" to "l}' "$1"; grep -v ' 200$' "$1" | head -20; } > "$1.x"; mv "$1.x" "$1"; cat "$1"
}
routers() { curl -s -m 5 -H 'Host: traefik.example' http://127.0.0.1:$PORT/api/http/routers | jq -r '.[]|[.provider,.name,.status]|@tsv' 2>/dev/null; }

docker network create --subnet 172.31.99.0/24 k3slab >/dev/null 2>&1 || true
echo "== images"
for t in "$OLD" "$NEW" "$FIXED"; do docker pull -q rancher/k3s:"$t" || die "pull $t"; docker run --rm rancher/k3s:"$t" --version | head -1; done
docker pull -q debian:13-slim >/dev/null

echo; echo "== 1. k3s $OLD, Traefik with the Gateway API on, and one app behind a Gateway"
start base "$OLD"
settled || die "gateway-api-crd never got deployed on $OLD"
K apply -f - < manifests/traefik-gateway.yaml
for _ in $(seq 1 90); do K get gatewayclass traefik >/dev/null 2>&1 && break; sleep 2; done
K apply -f - < manifests/shop.yaml
steady || { K get pods,gateways,httproutes -A; die "the app doesn't answer through its Gateway"; }
K get pods -A -o wide > "$OUT/1-pods.txt"; routers > "$OUT/1-routers.tsv"; cat "$OUT/1-routers.tsv"
head -2 "$OUT/results.tsv"
record base "on $OLD" 15
db > "$OUT/1-db.txt"
stop; copy base loop

echo; echo "== 2. the same cluster on $NEW, watched for $WATCH s"
start loop "$NEW"
docker exec $C cat /var/lib/rancher/k3s/server/manifests/$CHART.yaml | tee "$OUT/2-packaged-manifest.yaml"
joblog "$OUT/2-job.log"
looping || die "no retry loop on $NEW"
sleep 60                                       # let the rest of the upgrade finish before measuring
endlog "$OUT/2-job.log"; head -6 "$OUT/2-job.log"
echo "Helm says: $(description)"
printf 'secs\trevision\tdb_kb\twal_kb\thttp\tcpu_cores_since_last\n' | tee "$OUT/2-loop.tsv"
T0=$(now); R0=$(rev); cpu0=$(cpu); tl=$T0; c_first=$cpu0
while :; do
  read -r d w <<< "$(db)"; t=$(now); c=$(cpu)
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' $((t-T0)) "$(rev)" "$d" "$w" "$(http)" "$(awk "BEGIN{d=$t-$tl; if(d>2) printf \"%.2f\", ($c-$cpu0)/1e6/d; else printf \"-\"}")" | tee -a "$OUT/2-loop.tsv"
  tl=$t; cpu0=$c
  [ $((t-T0)) -ge "$WATCH" ] && break; sleep 30
done
T1=$(now); R1=$(rev); c_last=$(cpu)
awk "BEGIN{printf \"loop: %d failed tries in %d s, one every %.1f s; %.2f CPU cores on average\n\", $R1-$R0, $T1-$T0, ($T1-$T0)/($R1-$R0), ($c_last-$c_first)/1e6/($T1-$T0)}" | tee "$OUT/2-summary.txt"
releases | jq -c '.[]' | tee "$OUT/2-releases.txt"
K -n $NS get helmcharts -o wide | tee "$OUT/2-helmcharts.txt"
record loop "on $NEW" 30
routers > "$OUT/2-routers.tsv"; shoot traefik loop
headlamp
K -n $NS get events --sort-by=.lastTimestamp 2>/dev/null | grep "$CHART" | tail -8 | cut -c1-200 > "$OUT/2-events.txt"
stop

try() { # <case> <what it does, as a function>
  local case=$1 fn=$2
  echo; echo "== $case"
  copy loop "$case"; start "$case" "$NEW"; looping || die "the copy isn't looping"
  steady || die "the app doesn't answer on the copy"
  record "$case" before
  joblog "$OUT/$case-job.log"
  $fn
  [ "$case" = skip-only ] || settled || echo "   not deployed after 2 minutes"
  sleep 20                                     # give Traefik time to see any change
  record "$case" after "$CALM"
  endlog "$OUT/$case-job.log"; tail -24 "$OUT/$case-job.log" | cut -c1-290
  releases | jq -c '.[]' > "$OUT/$case-releases.txt"; tail -3 "$OUT/$case-releases.txt"
  routers > "$OUT/$case-routers.tsv"
}
again() { # <case>: restart k3s and look again
  restart "$1"; sleep 45
  record "$1" "after a restart" "$CALM"
}

patch_it() { K -n $NS patch helmchart $CHART --type merge -p '{"spec":{"forceConflicts":false}}'; }
skip_it() { docker exec $C touch /var/lib/rancher/k3s/server/manifests/$CHART.yaml.skip; echo "created $CHART.yaml.skip"; }
skip_restart() { skip_it; restart skip-only; }
skip_patch() { skip_it; patch_it; }
config_retry() { K apply -f - < manifests/config-retry.yaml; K -n $NS get helmchartconfig $CHART -o jsonpath='{.spec}'; echo; }
config_no_policy() { K apply -f - < manifests/config-no-policy.yaml; K -n $NS get helmchartconfig $CHART -o jsonpath='{.spec}'; echo; }

try patch patch_it; again patch; drop patch
try skip-only skip_restart; drop skip-only
try skip-and-patch skip_patch; again skip-and-patch; drop skip-and-patch

try config-retry config_retry
# the same cluster without the loop, for a fair CPU comparison
sleep 30; t=$(now); c=$(cpu); sleep 120
awk "BEGIN{printf \"no loop: %.2f CPU cores on average over %d s\n\", ($(cpu)-$c)/1e6/($(now)-$t), $(now)-$t}" | tee "$OUT/config-retry-cpu.txt"
db | tee "$OUT/config-retry-db.txt"
again config-retry; db | tee -a "$OUT/config-retry-db.txt"
echo "-- the same cluster upgraded to $FIXED, then the HelmChartConfig deleted"
stop; start config-retry "$FIXED"; settled; record config-retry "on $FIXED" "$CALM"
joblog "$OUT/config-removed-job.log"; K -n $NS delete helmchartconfig $CHART; sleep 15; settled
record config-retry "config removed" "$CALM"; endlog "$OUT/config-removed-job.log"; cut -c1-290 "$OUT/config-removed-job.log" | tail -6
drop config-retry

probe_and_apply() { probe "$OUT/config-no-policy-http.txt"; sleep 2; echo "applied at $(date +%T)"; config_no_policy; }
try config-no-policy probe_and_apply; endprobe "$OUT/config-no-policy-http.txt"
K get crd -o json | jq -r '.items[]|select(.spec.group=="gateway.networking.k8s.io")|[.metadata.name,.metadata.annotations["helm.sh/resource-policy"],.metadata.creationTimestamp]|@tsv' | tee "$OUT/config-no-policy-crds.tsv"
shoot traefik reinstall
K get gatewayclasses,gateways,httproutes -A 2>&1 | tee "$OUT/config-no-policy-objects.txt"
again config-no-policy; drop config-no-policy

echo; echo "== disable: the looping cluster started with --disable=$CHART"
copy loop disable; start disable "$NEW"; looping || die "the copy isn't looping"; record disable before
stop; start disable "$NEW" --disable=$CHART; joblog "$OUT/disable-job.log"; sleep 60
record disable after "$CALM"; endlog "$OUT/disable-job.log"; cut -c1-290 "$OUT/disable-job.log" | tail -12
K get gatewayclasses,gateways,httproutes -A 2>&1 | tee "$OUT/disable-objects.txt"
drop disable

echo; echo "== fixed: the looping cluster upgraded to $FIXED"
copy loop fixed; start fixed "$FIXED"; joblog "$OUT/fixed-job.log"; settled; sleep 20
record fixed after "$CALM"; endlog "$OUT/fixed-job.log"; cut -c1-290 "$OUT/fixed-job.log" | tail -12
drop fixed

echo; echo "== fresh: a new cluster installed on $NEW"
start fresh "$NEW"; joblog "$OUT/fresh-job.log"; sleep 90
record fresh after "$CALM"; endlog "$OUT/fresh-job.log"; cut -c1-290 "$OUT/fresh-job.log" | tail -12
echo "Helm says: $(description)"
echo "-- the same fresh cluster, then the HelmChartConfig from the k3s docs that adds the experimental CRDs"
joblog "$OUT/fresh-docs-config-job.log"; K apply -f - < manifests/docs-experimental.yaml; K -n $NS get helmchartconfig $CHART -o jsonpath='{.spec}'; echo; sleep 60
record fresh-docs-config after "$CALM"; endlog "$OUT/fresh-docs-config-job.log"; cut -c1-260 "$OUT/fresh-docs-config-job.log" | head -24
echo "experimental CRDs: $(K get crd -o name | grep -c x-k8s.io)" | tee "$OUT/fresh-docs-config-crds.txt"
echo "-- the same config with forceConflicts and failurePolicy written out"
joblog "$OUT/fresh-docs-config-fixed-job.log"; K apply -f - < manifests/docs-experimental-fixed.yaml; settled || echo "   not deployed after 2 minutes"
record fresh-docs-fixed after "$CALM"; endlog "$OUT/fresh-docs-config-fixed-job.log"; cut -c1-260 "$OUT/fresh-docs-config-fixed-job.log" | tail -8
echo "experimental CRDs: $(K get crd -o name | grep -c x-k8s.io)" | tee "$OUT/fresh-docs-config-fixed-crds.txt"
drop fresh

echo; echo "== all rows"; column -t -s "$(printf '\t')" "$OUT/results.tsv"
rm -rf work
echo "CHECK PASSED: the loop was reproduced and every way out was tried"
