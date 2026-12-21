#!/usr/bin/env bash
# Which PgBouncer version is inside the images, Helm charts and Linux packages people run, and with which settings?
# Reads versions and settings only. No login tests, no crafted packets, no exploit code.
# Needs Docker, skopeo, helm, curl, jq and python3. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
FIXED=1.26.2; CVES='CVE-2026-1456(7[89]|8[0-7])'
N=pgblab; R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"; W=$(mktemp -d)
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -f $(docker ps -aq --filter name=$N-) >/dev/null 2>&1; docker volume rm $N-sock >/dev/null 2>&1; docker network rm $N >/dev/null 2>&1; true; }
trap clean EXIT; clean; docker network create $N >/dev/null
FAIL=0
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
fail() { row "$1" ERROR "$2"; FAIL=1; }
tryhard() { local t; for t in 1 2 3 4; do "$@" && return 0; sleep $((t*8)); done; return 1; }
pull() { # A failed pull is an error in the results, never "doesn't exist".
  tryhard docker pull -q "$1" >/dev/null || { fail "$1" "could not pull"; return 1; }
  docker image inspect -f '{{index .RepoDigests 0}} created {{.Created}}' "$1" | sed "s|^|$1 |" >>"$OUT/images.txt"; }
verdict() { # version -> "1.26.2 or newer" / "older than 1.26.2"
  [ "$(printf '%s\n%s\n' "$FIXED" "$1" | sort -V | head -1)" = "$FIXED" ] && echo "$FIXED or newer" || echo "older than $FIXED"; }
version() { # image -> x.y.z; asks the program itself, wherever the image keeps it
  local i=$1 v p
  for p in pgbouncer /usr/bin/pgbouncer /usr/sbin/pgbouncer /usr/local/bin/pgbouncer /opt/pgbouncer/pgbouncer /opt/bitnami/pgbouncer/bin/pgbouncer /bin/pgbouncer; do
    v=$(docker run --rm --entrypoint "$p" "$i" --version 2>/dev/null | grep -oiE 'pgbouncer [0-9]+\.[0-9]+\.[0-9]+' | head -1 | cut -d' ' -f2)
    [ -n "$v" ] && { echo "$v"; return 0; }
  done; return 1; }
image() { # label, image
  pull "$2" || return 0; local v; v=$(version "$2") || { fail "$1" "no version from $2"; return 0; }
  row "$1" image "$2"; row "$1" pgbouncer "$v"; row "$1" verdict "$(verdict "$v")"; }

newest() { # label, repository, tag pattern   asks the 3 newest tags for their version; a tag name alone is never the proof
  local l=$1 t v best="" tags; tags=$(skopeo list-tags "docker://$2" 2>/dev/null | jq -r '.Tags[]' | grep -E "$3" | sort -V | tail -3)
  [ -n "$tags" ] || { fail "$l" "could not list tags"; return; }
  for t in $tags; do pull "$2:$t" || continue; v=$(version "$2:$t"); row "$l" "tag $t" "PgBouncer ${v:-unknown}"
    [ -n "$v" ] && [ "$(verdict "$v")" = "$FIXED or newer" ] && best=$t; done
  row "$l" "newest tag with the fix" "${best:-none in the 3 newest tags}"; }

echo "== 1. Images people pull by hand"
image "Docker Hub edoburu/pgbouncer:latest" edoburu/pgbouncer:latest
image "Docker Hub pgbouncer/pgbouncer:latest" pgbouncer/pgbouncer:latest
e=$(docker manifest inspect docker.io/bitnami/pgbouncer:latest 2>&1 >/dev/null); case "$e" in
  "") image "Docker Hub bitnami/pgbouncer:latest" bitnami/pgbouncer:latest;;
  *"no such manifest"*|*"not found"*) row "Docker Hub bitnami/pgbouncer:latest" image "no such tag any more";;
  *) fail "Docker Hub bitnami/pgbouncer:latest" "$e";; esac
newest "Docker Hub pgbouncer/pgbouncer" docker.io/pgbouncer/pgbouncer '^v?[0-9]+\.[0-9]+\.[0-9]+$'
image "Docker Hub bitnamilegacy/pgbouncer:latest" bitnamilegacy/pgbouncer:latest

echo "== 2. What the newest charts and operators start by default"
tryhard helm repo add cnpg https://cloudnative-pg.github.io/charts >/dev/null || fail "CloudNativePG" "chart repo"
tryhard helm repo add zalando https://opensource.zalando.com/postgres-operator/charts/postgres-operator >/dev/null || fail "Zalando" "chart repo"
tryhard helm repo add percona https://percona.github.io/percona-helm-charts >/dev/null || fail "Percona" "chart repo"
tryhard helm repo add airflow https://airflow.apache.org >/dev/null || fail "Airflow" "chart repo"
helm repo update >/dev/null
chart() { helm show chart "$1" 2>/dev/null | awk -F': *' '/^version:/{v=$2}/^appVersion:/{a=$2}END{gsub(/"/,"",a);print v" (app "a")"}'; }
val() { # chart, dotted path -> value; a map {repository|image, tag} is joined
  helm show values "$1" 2>/dev/null | python3 -c '
import sys,yaml
v=yaml.safe_load(sys.stdin)
for k in sys.argv[1].split("."): v=(v or {}).get(k) if isinstance(v,dict) else None
if isinstance(v,dict): v=(v.get("repository") or v.get("image") or "")+(":"+str(v["tag"]) if v.get("tag") else "")
print(v or "")' "$2"; }

c="CloudNativePG operator"; row "$c" chart "$(chart cnpg/cloudnative-pg)"
op=$(helm template x cnpg/cloudnative-pg 2>/dev/null | grep -oE 'ghcr.io/cloudnative-pg/cloudnative-pg:[^" ]+' | head -1); row "$c" operator_image "$op"
if pull "$op"; then
  id=$(docker create "$op"); docker export "$id" >"$W/op.tar"; docker rm "$id" >/dev/null
  def=$(tar -xOf "$W/op.tar" 2>/dev/null | grep -aoE 'ghcr\.io/cloudnative-pg/pgbouncer:[0-9]+\.[0-9]+\.[0-9]+(-[0-9a-z]+)*' | sort -u | paste -sd' ' -)
  rm -f "$W/op.tar"; row "$c" "default in the operator program" "${def:-not found}"
  for d in $def; do image "$c" "$d"; done
fi
c="Zalando postgres-operator"; row "$c" chart "$(chart zalando/postgres-operator)"
i=$(val zalando/postgres-operator configConnectionPooler.connection_pooler_image); [ -n "$i" ] && image "$c" "$i" || fail "$c" "no pooler image in values"
c="Percona Operator for PostgreSQL"; row "$c" chart "$(chart percona/pg-db)"
i=$(val percona/pg-db proxy.pgBouncer.image); row "$c" "image in values.yaml" "${i:-empty}"
[ -n "$i" ] || i=$(helm template x percona/pg-db 2>/dev/null | grep -iE 'image:.*pgbouncer' | head -1 | sed -E 's/.*image: *"?([^" ]+)"?.*/\1/')
[ -n "$i" ] && image "$c" "$i" || fail "$c" "no pgBouncer image found"
c="Crunchy Postgres for Kubernetes"; P=oci://registry.developers.crunchydata.com/crunchydata/pgo; row "$c" chart "$(chart $P)"
i=$(val $P relatedImages.pgbouncer.image); [ -n "$i" ] && image "$c" "$i" || fail "$c" "no pgbouncer image in values"
c="Apache Airflow chart"; row "$c" chart "$(chart airflow/airflow)"
i=$(val airflow/airflow images.pgbouncer); [ -n "$i" ] && image "$c" "$i" || fail "$c" "no pgbouncer image in values"
newest "$c" docker.io/apache/airflow '^airflow-pgbouncer-[0-9.]+-[0-9.]+$'
row "$c" "pgbouncer.enabled" "$(helm show values airflow/airflow | python3 -c 'import sys,yaml;print(yaml.safe_load(sys.stdin)["pgbouncer"]["enabled"])')"
helm template x airflow/airflow --set pgbouncer.enabled=true 2>/dev/null | python3 -c '
import sys,yaml,base64
for d in yaml.safe_load_all(sys.stdin):
  if d and d["kind"]=="Secret" and "pgbouncer.ini" in (d.get("data") or {}): print(base64.b64decode(d["data"]["pgbouncer.ini"]).decode())' >"$W/airflow.ini"
for k in auth_type auth_query pool_mode max_prepared_statements log_connections max_packet_size; do
  row "$c" "ini $k" "$(grep -E "^$k *=" "$W/airflow.ini" | head -1 | sed 's/^[^=]*= *//' | grep . || echo '(not set)')"; done

echo "== 3. Linux packages (a distribution can put a fix into an older version number, so the changelog is read too)"
deb() { # label, image
  pull "$2" || return 0
  docker run --rm --entrypoint sh "$2" -c 'apt-get update -qq >/dev/null 2>&1; cd /tmp; apt-get download -qq pgbouncer >/dev/null 2>&1; f=$(ls pgbouncer_*.deb | head -1); dpkg-deb -f "$f" Version; dpkg-deb -x "$f" x; zcat x/usr/share/doc/pgbouncer/changelog.Debian.gz | head -400' >"$W/deb" 2>/dev/null
  local v; v=$(head -1 "$W/deb"); [ -n "$v" ] || { fail "$1" "no package"; return 0; }
  row "$1" package "$v"; row "$1" verdict "$(verdict "$(echo "$v" | sed -E 's/^[0-9]+://;s/[-+~].*//')")"
  row "$1" "1.26.2 CVEs named in its changelog" "$(tail -n +2 "$W/deb" | grep -oE "$CVES" | sort -u | wc -l)"
  row "$1" "newest changelog entry" "$(tail -n +2 "$W/deb" | grep -m1 -E '^pgbouncer \(')"; }
deb "Debian 12" debian:12; deb "Debian 13" debian:13
deb "Ubuntu 22.04" ubuntu:22.04; deb "Ubuntu 24.04" ubuntu:24.04; deb "Ubuntu 26.04" ubuntu:26.04
deb "PostgreSQL apt repository (postgres:18 image)" postgres:18
for a in 3.22 3.23 3.24 3.25 edge; do
  pull alpine:$a || continue
  v=$(docker run --rm alpine:$a sh -c 'apk update -q >/dev/null 2>&1; apk policy pgbouncer' 2>/dev/null | sed -nE 's/^ +([0-9][^:]*):.*/\1/p' | tail -1)
  [ -n "$v" ] || { fail "Alpine $a" "no package"; continue; }
  row "Alpine $a" package "$v"; row "Alpine $a" verdict "$(verdict "${v%-r*}")"
  row "Alpine $a" "1.26.2 CVEs in Alpine's fix list" "$(for r in main community; do curl -fsS --retry 3 "https://secdb.alpinelinux.org/$([ $a = edge ] && echo edge || echo v$a)/$r.json"; done | jq -r '.packages[].pkg|select(.name=="pgbouncer")|.secfixes|tostring' 2>/dev/null | grep -oE "$CVES" | sort -u | wc -l)"
done
date -u +"versions read %FT%TZ"

echo "== 4. Settings a hand-started container really runs with (SHOW CONFIG)"
KEYS="auth_type auth_query auth_user pool_mode max_prepared_statements log_connections max_packet_size admin_users"
pull postgres:18 >/dev/null
docker run -d --name $N-db --network $N --network-alias db -e POSTGRES_PASSWORD=labonly postgres:18 >/dev/null
for _ in $(seq 60); do docker exec $N-db pg_isready -q -h 127.0.0.1 && break; sleep 1; done
show() { # label, image, port, docker args...   PgBouncer lets its own Unix user read SHOW CONFIG over the socket
  local l=$1 i=$2 p=$3 u q; shift 3
  docker volume rm $N-sock >/dev/null 2>&1
  docker run -d --name $N-b --network $N -v $N-sock:/tmp "$@" "$i" ${ARGS:-} >/dev/null || { fail "$l" "did not start"; return; }
  sleep 5; u=$(docker top $N-b -eo pid,uid,args 2>/dev/null | awk '/pgbouncer/{print $2; exit}')
  for _ in $(seq 20); do q=$(docker run --rm -v $N-sock:/tmp --user "${u:-0}" --entrypoint psql postgres:18 -w -h /tmp -p "$p" -U pgbouncer -d pgbouncer -AtF $'\t' -c 'SHOW CONFIG' 2>"$W/err") && [ -n "$q" ] && break
    # some images open no socket: then as the image's own admin user, with the password we gave it
    q=$(docker run --rm --network $N -e PGPASSWORD=labonly --entrypoint psql postgres:18 -w -h $N-b -p "$p" -U postgres -d pgbouncer -AtF $'\t' -c 'SHOW CONFIG' 2>>"$W/err") && [ -n "$q" ] && break; sleep 1; done
  if [ -z "$q" ]; then cat "$W/err"; docker logs $N-b 2>&1 | tail -15; fail "$l" "no SHOW CONFIG"
  else for k in $KEYS; do row "$l" "$k" "$(echo "$q" | awk -F'\t' -v k=$k '$1==k{print ($2==""?"(empty)":$2)}')"; done
       [ "$l" = "PgBouncer's own defaults" ] && echo "$q" >"$OUT/show-config-defaults.tsv"; fi
  docker rm -f $N-b >/dev/null; }
printf '[databases]\n* = host=db\n[pgbouncer]\nlisten_addr=*\nlisten_port=6432\nunix_socket_dir=/tmp\n' >"$W/min.ini"; chmod 755 "$W"; chmod 644 "$W/min.ini"
ARGS=/min.ini show "PgBouncer's own defaults" edoburu/pgbouncer:latest 6432 --entrypoint pgbouncer -v "$W/min.ini:/min.ini:ro" --user 70
show "edoburu/pgbouncer, database address only" edoburu/pgbouncer:latest 5432 -e DATABASE_URL=postgres://postgres:labonly@db/postgres
show "pgbouncer/pgbouncer, database address only" pgbouncer/pgbouncer:latest 6432 -e DATABASES_HOST=db -e DATABASES_USER=postgres -e DATABASES_PASSWORD=labonly
echo "== 5. Does roles.sql find the roles it should? (four made-up roles, two of them fine)"
docker exec -i $N-db psql -U postgres -qc "create role lab_ok login password 'x'; create role lab_expired login password 'x' valid until '2026-01-01'; create role lab_nopassword login; create role lab_group nologin"
row "roles.sql" finds "$(docker exec -i $N-db psql -U postgres -At <roles.sql | paste -sd' ' -)"
date -u +"end %FT%TZ"
sort -u "$OUT/images.txt" -o "$OUT/images.txt"
echo "errors: $FAIL"; exit $FAIL
