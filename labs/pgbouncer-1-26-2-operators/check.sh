#!/usr/bin/env bash
# Four Postgres operators, each installed as its chart comes, each asked for one small database with a pooler.
# Then: which PgBouncer version runs in the pod, and which settings did the operator write for it?
# And: is there an official image with the fix, can it be set, and does a normal app login still work?
# Reads versions and settings only. No login tests, no crafted packets, no exploit code.
# Needs Docker, kind, kubectl and helm. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
K=pgblab; R=$OUT/results.tsv; : >"$R"; FAIL=0; BEST=""
exec > >(tee "$OUT/run.log") 2>&1
trap 'kind delete cluster --name $K >/dev/null 2>&1' EXIT
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
date -u +"start %FT%TZ"
kind delete cluster --name $K >/dev/null 2>&1; kind create cluster --name $K --wait 120s 2>&1 | tail -2
row cluster kubernetes "$(kubectl version -o json | python3 -c 'import sys,json;print(json.load(sys.stdin)["serverVersion"]["gitVersion"])')"
KEYS='auth_type|auth_query|auth_user|pool_mode|max_prepared_statements|log_connections|max_packet_size|admin_users|auth_hba_file'
find_pod() { kubectl -n "$1" get pods -l "$2" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null; }
read_pooler() { # label, namespace, pod label, container
  local l=$1 ns=$2 sel=$3 c=$4 pod t=0
  while :; do pod=$(find_pod "$ns" "$sel"); [ -n "$pod" ] && kubectl -n "$ns" wait --for=condition=Ready pod/"$pod" --timeout=20s >/dev/null 2>&1 && break
    t=$((t+1)); [ $t -ge 24 ] && { row "$l" ERROR "pooler not ready"; FAIL=1; kubectl -n "$ns" get pods; kubectl -n "$ns" get events --sort-by=.lastTimestamp | tail -8; return; }; sleep 8; done
  row "$l" image "$(kubectl -n "$ns" get pod "$pod" -o jsonpath="{.spec.containers[?(@.name=='$c')].image}")"
  row "$l" digest "$(kubectl -n "$ns" get pod "$pod" -o jsonpath="{.status.containerStatuses[?(@.name=='$c')].imageID}" | sed 's/.*@//')"
  row "$l" pgbouncer "$(kubectl -n "$ns" exec "$pod" -c "$c" -- sh -c 'for p in pgbouncer /usr/bin/pgbouncer /usr/sbin/pgbouncer /opt/pgbouncer/pgbouncer /bin/pgbouncer; do "$p" --version 2>/dev/null && break; done' 2>/dev/null | grep -oiE 'pgbouncer [0-9.]+' | head -1 | cut -d' ' -f2)"
  # the file the running pgbouncer was started with, then the files that one includes
  local files; files=$(kubectl -n "$ns" exec "$pod" -c "$c" -- sh -c 'for d in /proc/[0-9]*; do tr "\0" " " <$d/cmdline 2>/dev/null; echo; done' 2>/dev/null | grep -E '^[^ ]*pgbouncer ' | grep -oE '/[^ ]+\.ini' | sort -u)
  files="$files $(for f in $files; do kubectl -n "$ns" exec "$pod" -c "$c" -- cat "$f" 2>/dev/null | sed -nE 's/^%include +//p'; done)"
  row "$l" config_files "$(echo $files)"
  local ini; ini=$(for f in $files; do kubectl -n "$ns" exec "$pod" -c "$c" -- cat "$f" 2>/dev/null; echo; done)
  echo "$ini" | sed -E 's/(password=)[^ ]*/\1***/g' >"$OUT/$(echo "$l" | tr 'A-Z ' 'a-z-').ini"
  local k; for k in $(echo $KEYS | tr '|' ' '); do
    row "$l" "$k" "$(echo "$ini" | grep -E "^ *$k *=" | sed -E 's/^[^=]*= *//' | sort -u | paste -sd'|' - | grep . || echo '(not set)')"; done; }

# Is there an image with the fix yet, can it be set on the pooler, and does the app still get in?
# asks the newest tags for their version, so a tag name alone is never the proof
newest_fixed() { # label, repository, tag pattern
  local l=$1 t v n=0 best=""; local tags; tags=$(skopeo list-tags "docker://$2" 2>/dev/null | python3 -c 'import sys,json;print("\n".join(json.loads(sys.stdin.read() or "{}").get("Tags",[])))' | grep -E "$3" | sort -V | tail -3)
  BEST=""
  [ -n "$tags" ] || { local e; e=$(skopeo list-tags "docker://$2" 2>&1 | tail -2); if grep -qiE 'unauthorized|denied|forbidden|not supported|40[1345]|no longer available' <<<"$e"; then row "$l" "newest tags" "this registry doesn't let anyone list them"
    else echo "$e"; row "$l" "newest tags" "could not list"; FAIL=1; fi; return; }
  for t in $tags; do docker pull -q "$2:$t" >/dev/null 2>&1 || { row "$l" "tag $t" "could not pull"; FAIL=1; continue; }
    v=""; for p in pgbouncer /usr/bin/pgbouncer /usr/sbin/pgbouncer /opt/pgbouncer/pgbouncer /bin/pgbouncer; do v=$(docker run --rm --entrypoint "$p" "$2:$t" --version 2>/dev/null | grep -oiE 'pgbouncer [0-9.]+' | head -1 | cut -d' ' -f2); [ -n "$v" ] && break; done
    row "$l" "tag $t" "PgBouncer ${v:-unknown}"
    [ -n "$v" ] && [ "$(printf '1.26.2\n%s\n' "$v" | sort -V | head -1)" = 1.26.2 ] && best="$2:$t"; docker rmi "$2:$t" >/dev/null 2>&1; done
  row "$l" "newest official image with the fix" "${best:-none in the 3 newest tags}"; BEST=$best; }
login() { # label, when, namespace, host, user, database, secret, secret key   one normal login with the app's own password
  # the pooler can be ready before the database behind it, so this keeps asking for up to 5 minutes and logs each refusal
  local pw out="" all t0=$SECONDS; pw=$(kubectl -n "$3" get secret "$7" -o jsonpath="{.data.$8}" | base64 -d)
  while :; do all=$(kubectl -n "$3" run "psql-$RANDOM" --rm -i --restart=Never --quiet --image=postgres:18 --env=PGPASSWORD="$pw" --env=PGSSLMODE=require --env=PGCONNECT_TIMEOUT=10 -- psql -h "$4" -U "$5" -d "$6" -Atc 'select 40+2' 2>&1); out=$(tail -1 <<<"$all"); [ "$out" = 42 ] && break
    echo "  $1, $((SECONDS-t0)) s: $(paste -sd' ' - <<<"$all" | cut -c1-400)"; [ $((SECONDS-t0)) -ge 300 ] && break; sleep 8; done
  echo "  $1: login tried for $((SECONDS-t0)) s"
  [ "$out" = 42 ] && row "$1" "app login $2" works || { row "$1" "app login $2" "failed: $out"; FAIL=1; }; }
swap() { # label, namespace, pod label, container, image   waits until only pods with the new image are left
  local t; for t in $(seq 40); do [ "$(kubectl -n "$2" get pods -l "$3" -o jsonpath='{range .items[*]}{.spec.containers[?(@.name=="'$4'")].image}{"\n"}{end}' | sort -u)" = "$5" ] && break; sleep 5; done
  kubectl -n "$2" wait --for=condition=Ready pod -l "$3" --timeout=120s >/dev/null 2>&1
  row "$1" "pgbouncer after the change" "$(kubectl -n "$2" exec "$(find_pod "$2" "$3")" -c "$4" -- sh -c 'for p in pgbouncer /usr/bin/pgbouncer /opt/pgbouncer/pgbouncer /bin/pgbouncer; do "$p" --version 2>/dev/null && break; done' 2>/dev/null | grep -oiE 'pgbouncer [0-9.]+' | head -1 | cut -d' ' -f2)"; }

echo "== CloudNativePG"
helm repo add cnpg https://cloudnative-pg.github.io/charts >/dev/null
helm install cnpg cnpg/cloudnative-pg -n cnpg --create-namespace --wait --timeout 5m >/dev/null || FAIL=1
for t in 1 2 3 4 5 6; do kubectl apply -f - <<'Y' && break
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata: { name: db, namespace: cnpg }
spec: { instances: 1, storage: { size: 1Gi } }
---
apiVersion: postgresql.cnpg.io/v1
kind: Pooler
metadata: { name: db-pooler, namespace: cnpg }
spec: { cluster: { name: db }, instances: 1, type: rw, pgbouncer: {} }
Y
sleep 8; done
read_pooler "CloudNativePG" cnpg cnpg.io/poolerName=db-pooler pgbouncer
row "CloudNativePG" chart "$(helm -n cnpg list -o json | python3 -c 'import sys,json;d=json.load(sys.stdin)[0];print(d["chart"],d["app_version"])')"
row "CloudNativePG" "which-version.sh says" "$(bash which-version.sh | grep "^cnpg " | paste -sd'|' -)"
login "CloudNativePG" before cnpg db-pooler app app db-app password
row "CloudNativePG" "login rules the operator wrote" "$(kubectl -n cnpg exec "$(find_pod cnpg cnpg.io/poolerName=db-pooler)" -c pgbouncer -- cat /controller/configs/pg_hba.conf 2>/dev/null | sed -E 's/#.*//;s/[[:space:]]+/ /g;s/^ //;s/ $//' | grep . | paste -sd'|' -)"
newest_fixed "CloudNativePG" ghcr.io/cloudnative-pg/pgbouncer '^1\.[0-9]+\.[0-9]+$'
if [ -n "$BEST" ]; then kubectl -n cnpg patch pooler db-pooler --type merge -p "{\"spec\":{\"pgbouncer\":{\"image\":\"$BEST\"}}}"
  swap "CloudNativePG" cnpg cnpg.io/poolerName=db-pooler pgbouncer "$BEST"; login "CloudNativePG" after cnpg db-pooler app app db-app password; fi
helm uninstall cnpg -n cnpg >/dev/null 2>&1; kubectl delete ns cnpg --wait=false >/dev/null

echo "== Zalando"
helm repo add zalando https://opensource.zalando.com/postgres-operator/charts/postgres-operator >/dev/null
helm install zal zalando/postgres-operator -n zal --create-namespace --wait --timeout 5m >/dev/null || FAIL=1
for t in 1 2 3 4 5 6; do kubectl apply -f - <<'Y' && break
apiVersion: acid.zalan.do/v1
kind: postgresql
metadata: { name: acid-db, namespace: zal }
spec:
  teamId: acid
  numberOfInstances: 1
  enableConnectionPooler: true
  volume: { size: 1Gi }
  postgresql: { version: "17" }
  databases: { app: app }
  users: { app: [] }
Y
sleep 8; done
read_pooler "Zalando" zal application=db-connection-pooler connection-pooler
row "Zalando" chart "$(helm -n zal list -o json | python3 -c 'import sys,json;d=json.load(sys.stdin)[0];print(d["chart"],d["app_version"])')"
row "Zalando" "which-version.sh says" "$(bash which-version.sh | grep "^zal " | paste -sd'|' -)"
login "Zalando" before zal acid-db-pooler app app app.acid-db.credentials.postgresql.acid.zalan.do password
newest_fixed "Zalando" ghcr.io/zalando/postgres-operator/pgbouncer '^v?[0-9]+\.[0-9]+\.[0-9]+$'
if [ -n "$BEST" ]; then kubectl -n zal patch postgresql acid-db --type merge -p "{\"spec\":{\"connectionPooler\":{\"dockerImage\":\"$BEST\"}}}"
  swap "Zalando" zal application=db-connection-pooler connection-pooler "$BEST"; login "Zalando" after zal acid-db-pooler app app app.acid-db.credentials.postgresql.acid.zalan.do password; fi
# the setting for people who have to wait for an image: session pooling, set on one database cluster
kubectl -n zal patch postgresql acid-db --type merge -p '{"spec":{"connectionPooler":{"mode":"session"}}}'
m=""; for t in $(seq 40); do kubectl -n zal rollout status deploy/acid-db-pooler --timeout=60s >/dev/null 2>&1
  m=$(kubectl -n zal get pods -l application=db-connection-pooler --field-selector=status.phase=Running -o name | while read -r p; do kubectl -n zal exec "$p" -c connection-pooler -- grep -E '^pool_mode' /etc/pgbouncer/pgbouncer.ini </dev/null 2>/dev/null; done | sort -u | paste -sd'|' -)
  [ "$m" = "pool_mode = session" ] && break; sleep 5; done
row "Zalando" "pool_mode after mode: session" "${m:-unknown}"; [ "$m" = "pool_mode = session" ] || FAIL=1
login "Zalando" "with session pooling" zal acid-db-pooler app app app.acid-db.credentials.postgresql.acid.zalan.do password
kubectl delete ns zal --wait=false >/dev/null

echo "== Percona"
helm repo add percona https://percona.github.io/percona-helm-charts >/dev/null
helm install pop percona/pg-operator -n per --create-namespace --wait --timeout 5m >/dev/null || FAIL=1
helm install pdb percona/pg-db -n per --set 'instances[0].name=i1,instances[0].replicas=1,instances[0].dataVolumeClaimSpec.accessModes[0]=ReadWriteOnce,instances[0].dataVolumeClaimSpec.resources.requests.storage=1Gi' --set proxy.pgBouncer.replicas=1 --set pmm.enabled=false >/dev/null || FAIL=1
read_pooler "Percona" per postgres-operator.crunchydata.com/role=pgbouncer pgbouncer
row "Percona" chart "$(helm -n per list -o json | python3 -c 'import sys,json;print(", ".join(sorted(d["chart"]+" "+d["app_version"] for d in json.load(sys.stdin))))')"
row "Percona" "which-version.sh says" "$(bash which-version.sh | grep "^per " | paste -sd'|' -)"
login "Percona" before per pdb-pg-db-pgbouncer pdb-pg-db pdb-pg-db pdb-pg-db-pguser-pdb-pg-db password
newest_fixed "Percona" docker.io/percona/percona-pgbouncer '^1\.[0-9]+\.[0-9]+(-[0-9]+)?$'
if [ -n "$BEST" ]; then helm upgrade pdb percona/pg-db -n per --reuse-values --set proxy.pgBouncer.image="$BEST" >/dev/null || FAIL=1
  swap "Percona" per postgres-operator.crunchydata.com/role=pgbouncer pgbouncer "$BEST"; login "Percona" after per pdb-pg-db-pgbouncer pdb-pg-db pdb-pg-db pdb-pg-db-pguser-pdb-pg-db password; fi
kubectl delete ns per --wait=false >/dev/null

echo "== Crunchy"
helm install pgo oci://registry.developers.crunchydata.com/crunchydata/pgo -n cru --create-namespace --wait --timeout 5m >/dev/null || FAIL=1
V=$(kubectl get crd postgresclusters.postgres-operator.crunchydata.com -o jsonpath='{.spec.versions[?(@.storage==true)].name}'); row "Crunchy" api_version "$V"
for t in 1 2 3 4 5 6; do kubectl apply -f - <<Y && break
apiVersion: postgres-operator.crunchydata.com/$V
kind: PostgresCluster
metadata: { name: db, namespace: cru }
spec:
  postgresVersion: 17
  instances:
    - name: i1
      dataVolumeClaimSpec: { accessModes: [ReadWriteOnce], resources: { requests: { storage: 1Gi } } }
  backups:
    pgbackrest:
      repos:
        - name: repo1
          volume: { volumeClaimSpec: { accessModes: [ReadWriteOnce], resources: { requests: { storage: 1Gi } } } }
  proxy: { pgBouncer: { replicas: 1 } }
Y
sleep 8; done
read_pooler "Crunchy" cru postgres-operator.crunchydata.com/role=pgbouncer pgbouncer
row "Crunchy" chart "$(helm -n cru list -o json | python3 -c 'import sys,json;d=json.load(sys.stdin)[0];print(d["chart"],d["app_version"])')"
row "Crunchy" "which-version.sh says" "$(bash which-version.sh | grep "^cru " | paste -sd'|' -)"
login "Crunchy" before cru db-pgbouncer db db db-pguser-db password
newest_fixed "Crunchy" registry.developers.crunchydata.com/crunchydata/crunchy-pgbouncer '^ubi9-1\.[0-9]+-[0-9]+$'
if [ -n "$BEST" ]; then kubectl -n cru patch postgrescluster db --type merge -p "{\"spec\":{\"proxy\":{\"pgBouncer\":{\"image\":\"$BEST\"}}}}"
  swap "Crunchy" cru postgres-operator.crunchydata.com/role=pgbouncer pgbouncer "$BEST"; login "Crunchy" after cru db-pgbouncer db db db-pguser-db password; fi
date -u +"end %FT%TZ"; echo "errors: $FAIL"; exit $FAIL
