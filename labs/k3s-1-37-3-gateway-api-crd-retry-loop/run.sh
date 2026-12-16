#!/usr/bin/env bash
# k3s v1.37.3 and its packaged gateway-api-crd chart: the retry loop after an upgrade from v1.37.2, and each way out.
# Every way out starts from a copy of the same looping cluster (its data volumes are copied while k3s is stopped).
# SCREENSHOTS=1 also saves pictures of the cluster's own Traefik dashboard. Output: $OUT (run.log, results.tsv, raw files).
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
OLD=${OLD:-v1.37.2-k3s1}; NEW=${NEW:-v1.37.3-k3s1}; FIXED=${FIXED:-v1.37.4-rc3-k3s1}
WATCH=${WATCH:-600}          # seconds to watch the loop
CALM=${CALM:-40}             # seconds to watch after a way out, and again after a restart
PORT=${PORT:-18080}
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
settled() { # waits for the newest release to be deployed and to stay that way for 5 s
  local i a; for i in $(seq 1 60); do [ "$(state)" = deployed ] && { a=$(rev); sleep 5; [ "$(state)$(rev)" = "deployed$a" ] && return 0; }; sleep 2; done; return 1
}
looping() { # waits until the loop has written two more failed releases
  local i a; a=$(rev); for i in $(seq 1 90); do [ "$(rev)" -ge $((a+2)) ] && [ "$(state)" = failed ] && return 0; sleep 2; done; return 1
}
joblog() { # <file>: keeps the helm job's own output while a step runs (the job is deleted after each try)
  ( while :; do K -n $NS logs -f job/helm-install-$CHART --tail=-1 2>/dev/null | grep --line-buffered -E '^\+ helm |^\+ .*(uninstall|upgrade) |Error|UPGRADE|INSTALL|uninstalled|Deleted|deployed|^STATUS|^REVISION|level=WARN' ; sleep 0.5; done > "$1" ) & LOGPID=$!
}
endlog() { kill $LOGPID 2>/dev/null; wait $LOGPID 2>/dev/null; head -c 12000 "$1" > "$1.x"; mv "$1.x" "$1"; }
shoot() { # <step>; a missing screenshot never fails the lab
  [ "${SCREENSHOTS:-0}" = 1 ] || return 0
  [ -x work/venv/bin/python ] || { python3 -m venv work/venv && work/venv/bin/pip install -q playwright==1.55.0 || return 0; }
  timeout 90 work/venv/bin/python screenshots.py $PORT "$OUT" "$1" 2>&1 | tail -3; return 0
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
for _ in $(seq 1 90); do [ "$(http)" = 200 ] && break; sleep 2; done
[ "$(http)" = 200 ] || { K get pods,gateways,httproutes -A; die "the app doesn't answer through its Gateway"; }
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
endlog "$OUT/2-job.log"; head -12 "$OUT/2-job.log"
echo "Helm says: $(description)"
printf 'secs\trevision\tdb_kb\twal_kb\thttp\tcpu_cores_since_last\n' | tee "$OUT/2-loop.tsv"
T0=$(now); R0=$(rev); cpu0=$(cpu); tl=$T0; c_first=$cpu0
while :; do
  read -r d w <<< "$(db)"; t=$(now); c=$(cpu)
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' $((t-T0)) "$(rev)" "$d" "$w" "$(http)" "$(awk "BEGIN{d=$t-$tl; printf \"%.2f\", d>0 ? ($c-$cpu0)/1e6/d : 0}")" | tee -a "$OUT/2-loop.tsv"
  tl=$t; cpu0=$c
  [ $((t-T0)) -ge "$WATCH" ] && break; sleep 30
done
T1=$(now); R1=$(rev); c_last=$(cpu)
awk "BEGIN{printf \"loop: %d failed tries in %d s, one every %.1f s; %.2f CPU cores on average\n\", $R1-$R0, $T1-$T0, ($T1-$T0)/($R1-$R0), ($c_last-$c_first)/1e6/($T1-$T0)}" | tee "$OUT/2-summary.txt"
releases | jq -c '.[]' | tee "$OUT/2-releases.txt"
K -n $NS get helmcharts -o wide | tee "$OUT/2-helmcharts.txt"
record loop "on $NEW" 30
routers > "$OUT/2-routers.tsv"; shoot loop
K -n $NS get events --sort-by=.lastTimestamp 2>/dev/null | grep "$CHART" | tail -8 | cut -c1-200 > "$OUT/2-events.txt"
stop

try() { # <case> <what it does, as a function>
  local case=$1 fn=$2
  echo; echo "== $case"
  copy loop "$case"; start "$case" "$NEW"; looping || die "the copy isn't looping"
  record "$case" before
  joblog "$OUT/$case-job.log"
  $fn
  settled || echo "   not deployed after 2 minutes"
  sleep 20                                     # give Traefik time to see any change
  record "$case" after "$CALM"
  endlog "$OUT/$case-job.log"; cat "$OUT/$case-job.log" | cut -c1-260 | awk '!s[$0]++' | head -30
  releases | jq -c '.[]' > "$OUT/$case-releases.txt"; tail -3 "$OUT/$case-releases.txt"
  routers > "$OUT/$case-routers.tsv"
}
again() { # <case>: restart k3s and look again
  docker restart -t 60 $C >/dev/null; ready; sleep 45
  record "$1" "after a restart" "$CALM"
}

patch_it() { K -n $NS patch helmchart $CHART --type merge -p '{"spec":{"forceConflicts":false}}'; }
skip_it() { docker exec $C touch /var/lib/rancher/k3s/server/manifests/$CHART.yaml.skip; echo "created $CHART.yaml.skip"; }
skip_restart() { skip_it; docker restart -t 60 $C >/dev/null; ready; }
skip_patch() { skip_it; patch_it; }
config_retry() { K apply -f - < manifests/config-retry.yaml; K -n $NS get helmchartconfig $CHART -o jsonpath='{.spec}'; echo; }
config_no_policy() { K apply -f - < manifests/config-no-policy.yaml; K -n $NS get helmchartconfig $CHART -o jsonpath='{.spec}'; echo; }

try patch patch_it; again patch; drop patch
try skip-only skip_restart; drop skip-only
try skip-and-patch skip_patch; again skip-and-patch; drop skip-and-patch

try config-retry config_retry
# the same cluster without the loop, for a fair CPU comparison
sleep 30; t=$(now); c=$(cpu); sleep 180
awk "BEGIN{printf \"no loop: %.2f CPU cores on average over %d s\n\", ($(cpu)-$c)/1e6/($(now)-$t), $(now)-$t}" | tee "$OUT/config-retry-cpu.txt"
db | tee "$OUT/config-retry-db.txt"
again config-retry; drop config-retry

try config-no-policy config_no_policy
shoot reinstall
K get gatewayclasses,gateways,httproutes -A 2>&1 | tee "$OUT/config-no-policy-objects.txt"
again config-no-policy; drop config-no-policy

echo; echo "== disable: the looping cluster started with --disable=$CHART"
copy loop disable; start disable "$NEW"; looping || die "the copy isn't looping"; record disable before
stop; start disable "$NEW" --disable=$CHART; joblog "$OUT/disable-job.log"; sleep 60
record disable after "$CALM"; endlog "$OUT/disable-job.log"; awk '!s[$0]++' "$OUT/disable-job.log" | cut -c1-260 | head
K get gatewayclasses,gateways,httproutes -A 2>&1 | tee "$OUT/disable-objects.txt"
drop disable

echo; echo "== fixed: the looping cluster upgraded to $FIXED"
copy loop fixed; start fixed "$FIXED"; joblog "$OUT/fixed-job.log"; settled; sleep 20
record fixed after "$CALM"; endlog "$OUT/fixed-job.log"; awk '!s[$0]++' "$OUT/fixed-job.log" | cut -c1-260 | head
drop fixed

echo; echo "== fresh: a new cluster installed on $NEW"
start fresh "$NEW"; joblog "$OUT/fresh-job.log"; sleep 90
record fresh after "$CALM"; endlog "$OUT/fresh-job.log"; awk '!s[$0]++' "$OUT/fresh-job.log" | cut -c1-260 | head
echo "Helm says: $(description)"
drop fresh

echo; echo "== all rows"; column -t -s "$(printf '\t')" "$OUT/results.tsv"
rm -rf work
echo "CHECK PASSED: the loop was reproduced and every way out was tried"
