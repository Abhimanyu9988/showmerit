#!/usr/bin/env bash
# Four Postgres operators, each installed as its chart comes, each asked for one small database with a pooler.
# Then: which PgBouncer version runs in the pod, and which settings did the operator write for it?
# Reads versions and settings only. No login tests, no crafted packets, no exploit code.
# Needs Docker, kind, kubectl and helm. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
K=pgblab; R=$OUT/results.tsv; : >"$R"; FAIL=0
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
  local files; files=$(kubectl -n "$ns" exec "$pod" -c "$c" -- sh -c 'tr "\0" "\n" </proc/1/cmdline; for d in /proc/[0-9]*; do tr "\0" "\n" <$d/cmdline 2>/dev/null; done; ls -d /etc/pgbouncer/*.ini /etc/pgbouncer/*/*.ini /controller/configs/*.ini 2>/dev/null' 2>/dev/null | grep -E '^/.*\.ini$' | sort -u)
  row "$l" config_files "$(echo $files)"
  local ini; ini=$(for f in $files; do kubectl -n "$ns" exec "$pod" -c "$c" -- cat "$f" 2>/dev/null; echo; done)
  echo "$ini" | sed -E 's/(password=)[^ ]*/\1***/g' >"$OUT/$(echo "$l" | tr 'A-Z ' 'a-z-').ini"
  local k; for k in $(echo $KEYS | tr '|' ' '); do
    row "$l" "$k" "$(echo "$ini" | grep -E "^ *$k *=" | sed -E 's/^[^=]*= *//' | sort -u | paste -sd'|' - | grep . || echo '(not set)')"; done; }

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
kubectl delete ns zal --wait=false >/dev/null

echo "== Percona"
helm repo add percona https://percona.github.io/percona-helm-charts >/dev/null
helm install pop percona/pg-operator -n per --create-namespace --wait --timeout 5m >/dev/null || FAIL=1
helm install pdb percona/pg-db -n per --set 'instances[0].name=i1,instances[0].replicas=1,instances[0].dataVolumeClaimSpec.accessModes[0]=ReadWriteOnce,instances[0].dataVolumeClaimSpec.resources.requests.storage=1Gi' --set proxy.pgBouncer.replicas=1 --set pmm.enabled=false >/dev/null || FAIL=1
read_pooler "Percona" per postgres-operator.crunchydata.com/role=pgbouncer pgbouncer
row "Percona" chart "$(helm -n per list -o json | python3 -c 'import sys,json;print(", ".join(sorted(d["chart"]+" "+d["app_version"] for d in json.load(sys.stdin))))')"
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
date -u +"end %FT%TZ"; echo "errors: $FAIL"; exit $FAIL
