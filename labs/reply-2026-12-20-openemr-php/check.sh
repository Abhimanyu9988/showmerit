#!/usr/bin/env bash
# OpenEMR's 8.6.0 Docker image and the PHP fixes of 17 December 2026: which PHP it has, and what changing the
# Alpine version in their own Dockerfile gives, on amd64 and on arm64.
# Reads versions only. There is no exploit code here. Needs Docker, git and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
TAG=${TAG:-8.6.0}; REL=${REL:-rel-860}; IMG=openemr/openemr:$TAG; N=oephp; R=$OUT/results.tsv; U=http://127.0.0.1:8090; W=$(mktemp -d)
DB=${DB:-mariadb:12.3.4}; H=/var/www/localhost/htdocs/openemr
: >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $N-a $N-db >/dev/null 2>&1 || true; docker volume rm $N-sites $N-dbdata >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean; docker network create $N >/dev/null
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
retry() { local t; for t in 1 2 3 4 5; do "$@" && return 0; sleep $((t*10)); done; echo "gave up: $*"; exit 1; }
pull() { retry docker pull -q "$1" >/dev/null; docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }

echo "== 1. PHP 8.5 in Alpine's own package lists, per processor type"
for v in v3.24 v3.25 edge; do for a in x86_64 aarch64; do
  retry curl -fsS --max-time 60 "https://dl-cdn.alpinelinux.org/alpine/$v/community/$a/APKINDEX.tar.gz" -o "$W/i.tgz"
  tar -xzOf "$W/i.tgz" APKINDEX >"$W/i"
  for p in php85 php85-apache2; do
    row "alpine $v $a" $p "$(awk -v p=$p '/^P:/{n=substr($0,3)} /^V:/{if(n==p) print substr($0,3)}' "$W/i" | sort -u | paste -sd, -)"
  done
done; done

echo "== 2. The published images, both processor types"
retry docker run --privileged --rm tonistiigi/binfmt --install arm64 >/dev/null
for t in $TAG latest dev next; do
  if ! docker buildx imagetools inspect --raw openemr/openemr:$t >"$W/m" 2>"$W/e"; then cat "$W/e"; row "openemr:$t" image "not found"; continue; fi
  for a in amd64 arm64; do
    d=$(python3 -c 'import json,sys
m=json.load(open(sys.argv[1]))
print(next((x["digest"] for x in m.get("manifests",[]) if x["platform"]["architecture"]==sys.argv[2]),""))' "$W/m" $a)
    [ -n "$d" ] || { row "openemr:$t $a" image "not there"; continue; }
    retry docker pull -q --platform linux/$a openemr/openemr@$d >/dev/null
    echo "openemr/openemr:$t $a $d created $(docker image inspect -f '{{.Created}}' openemr/openemr@$d)" | tee -a "$OUT/images.txt"
    row "openemr:$t $a" alpine "$(docker run --rm --platform linux/$a --entrypoint cat openemr/openemr@$d /etc/alpine-release)"
    row "openemr:$t $a" php "$(docker run --rm --platform linux/$a --entrypoint php openemr/openemr@$d -r 'echo PHP_VERSION;')"
  done
done

echo "== 3. Their own Dockerfile from $REL, only the Alpine version changed"
retry git clone -q --depth 1 -b "$REL" https://github.com/openemr/openemr "$W/src"
git -C "$W/src" log -1 --format="$REL at %H %cI" | tee -a "$OUT/images.txt"
C=$W/src/docker/release
grep -E '^ARG (ALPINE_VERSION|PHP_VERSION|PHP_MIN_VERSION)=' "$C/Dockerfile" | tee "$OUT/dockerfile-args.txt"
# The version line stays the same in their file here; --build-arg does the same as editing ARG ALPINE_VERSION.
base() { # label, arch, extra build args
  local l=$1 a=$2; shift 2
  if docker buildx build --load --no-cache --platform linux/$a --target base "$@" -t $N-base-$a "$C" >"$W/b" 2>&1; then
    row "$l" build ok; row "$l" php "$(docker run --rm --platform linux/$a --entrypoint php $N-base-$a -r 'echo PHP_VERSION;')"
  else row "$l" build "refused or failed"; grep -E "ERROR|unable|breaks|required|php85" "$W/b" | tail -8; fi; }
for a in amd64 arm64; do
  base "base stage, Alpine 3.25, $a" $a --build-arg ALPINE_VERSION=3.25
  base "base stage, Alpine 3.25, PHP_MIN_VERSION=8.5.14, $a" $a --build-arg ALPINE_VERSION=3.25 --build-arg PHP_MIN_VERSION=8.5.14
done
base "base stage, Alpine 3.24, PHP_MIN_VERSION=8.5.14, amd64" amd64 --build-arg PHP_MIN_VERSION=8.5.14

echo "== 4. A running 8.6.0, then the whole image on Alpine 3.25 with the same data (amd64)"
pull $IMG; pull $DB
docker run -d --name $N-db --network $N --network-alias mysql -e MYSQL_ROOT_PASSWORD=root -v $N-dbdata:/var/lib/mysql $DB mariadbd --character-set-server=utf8mb4 >/dev/null
for _ in $(seq 60); do docker exec $N-db healthcheck.sh --su-mysql --connect --innodb_initialized >/dev/null 2>&1 && break; sleep 2; done
sql() { docker exec $N-db mariadb -uroot -proot -N openemr -e "$1"; }
start() { docker rm -f $N-a >/dev/null 2>&1 || true
  docker run -d --name $N-a --network $N -p 127.0.0.1:8090:80 -v $N-sites:$H/sites -e MYSQL_HOST=mysql -e MYSQL_ROOT_PASS=root -e MYSQL_USER=openemr -e MYSQL_PASS=openemr -e OE_USER=admin -e OE_PASS=pass "$1" >/dev/null
  for _ in $(seq 150); do docker exec $N-a curl -fskL https://localhost/meta/health/readyz >"$W/h" 2>/dev/null && return 0; sleep 2; done; docker logs --tail 40 $N-a; return 1; }
look() { # label
  row "$1" alpine "$(docker exec $N-a cat /etc/alpine-release)"
  row "$1" php_cli "$(docker exec $N-a php -r 'echo PHP_VERSION;')"
  # asked through the web server, so it is the PHP inside Apache; the file is deleted again
  docker exec $N-a sh -c "echo '<?php echo PHP_VERSION,\" \",PHP_SAPI,\" jit=\",(opcache_get_status(false)[\"jit\"][\"on\"]??false)?\"on\":\"off\";' >$H/public/labv.php; chmod 644 $H/public/labv.php"
  row "$1" php_in_apache "$(docker exec $N-a curl -sk https://localhost/public/labv.php | head -c 200)"; docker exec $N-a rm -f $H/public/labv.php
  row "$1" login_page "$(curl -s -o /dev/null -w '%{http_code}' -L --max-time 20 "$U/interface/login/login.php?site=default")"
  row "$1" patient "$(sql "select concat(fname,' ',lname) from patient_data where pid=990001")"
  row "$1" file_in_sites "$(docker exec $N-a cat $H/sites/default/documents/lab.txt 2>&1 | head -c 100)"
  row "$1" db_version "$(sql 'select concat(v_major,".",v_minor,".",v_patch," db ",v_database) from version')"; }
start $IMG
sql "insert into patient_data (pid,pubpid,fname,lname) values (990001,'990001','Lab','Patient')"
docker exec $N-a sh -c "echo kept >$H/sites/default/documents/lab.txt; chown apache $H/sites/default/documents/lab.txt"
look "published $TAG"
if docker buildx build --load --no-cache --build-arg ALPINE_VERSION=3.25 --build-arg PHP_MIN_VERSION=8.5.14 -t $N-325 "$C" >"$W/b" 2>&1; then
  row "whole image on Alpine 3.25" build ok
  if start $N-325; then look "whole image on Alpine 3.25"; else row "whole image on Alpine 3.25" starts no; fi
  comm -3 <(docker run --rm --entrypoint php $IMG -m | sort -u) <(docker run --rm --entrypoint php $N-325 -m | sort -u) >"$OUT/php-modules.diff"
  row "whole image on Alpine 3.25" "php modules that differ from $TAG" "$(grep -c . "$OUT/php-modules.diff" || true)"
  echo "-- container log:"; docker logs $N-a 2>&1 | tail -25
else row "whole image on Alpine 3.25" build failed; tail -40 "$W/b"; fi
rm -rf "$W" 2>/dev/null || true; date -u +"end %FT%TZ"; sha256sum "$R"
