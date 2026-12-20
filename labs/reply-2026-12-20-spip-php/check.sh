#!/usr/bin/env bash
# ipeos/spip in Docker and the PHP fixes of 17 December 2026: which PHP it has, whether it meets the conditions of
# the five critical bugs as it comes, and how to get PHP 8.4.29 without losing the site.
# Reads versions and settings only. There is no exploit code here. Needs Docker, git and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"; LAB_DIR=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
IMG=${IMG:-ipeos/spip:4.4}; NEWBASE=${NEWBASE:-php:8.4.29-apache-trixie}; DB=${DB:-mariadb:11.8}
N=spipphp; R=$OUT/results.tsv; U=http://127.0.0.1:8090; W=$(mktemp -d); H=/var/www/html
: >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $N-a $N-db >/dev/null 2>&1 || true; docker volume rm $N-html $N-dbdata >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean; docker network create $N >/dev/null
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
retry() { local t; for t in 1 2 3 4 5; do "$@" && return 0; sleep $((t*10)); done; echo "gave up: $*"; exit 1; }
pull() { retry docker pull -q "$1" >/dev/null; docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }

echo "== 1. The published tags"
for t in 4.4 4.4.34 latest; do pull ipeos/spip:$t; row "ipeos/spip:$t" php "$(docker run --rm --entrypoint php ipeos/spip:$t -r 'echo PHP_VERSION;')"; done
pull $DB; pull "$NEWBASE"

echo "== 2. A site on the published image"
docker run -d --name $N-db --network $N --network-alias db -e MYSQL_ROOT_PASSWORD=root -e MYSQL_DATABASE=spip -e MYSQL_USER=spip -e MYSQL_PASSWORD=labpass -v $N-dbdata:/var/lib/mysql $DB >/dev/null
for _ in $(seq 60); do docker exec $N-db healthcheck.sh --connect --innodb_initialized >/dev/null 2>&1 && break; sleep 2; done
sql() { docker exec $N-db mariadb -uroot -proot -N spip -e "$1"; }
start() { docker rm -f $N-a >/dev/null 2>&1 || true
  docker run -d --name $N-a --network $N -p 127.0.0.1:8090:80 -v $N-html:$H -e SPIP_DB_HOST=db -e SPIP_DB_PASS=labpass -e SPIP_ADMIN_PASS=LabAdmin-123 -e SPIP_SITE_ADDRESS=$U "$1" >/dev/null
  for _ in $(seq 90); do [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 $U/)" = 200 ] && return 0; sleep 2; done; docker logs --tail 40 $N-a; return 1; }
look() { # label
  local l=$1 k v
  row "$l" php_cli "$(docker exec $N-a php -r 'echo PHP_VERSION;')"
  docker cp probe.php $N-a:$H/labprobe.php >/dev/null; docker exec $N-a chmod 644 $H/labprobe.php
  curl -s --max-time 20 $U/labprobe.php >"$W/p"; docker exec $N-a rm -f $H/labprobe.php
  while IFS=$'\t' read -r k v; do row "$l, through the web server" "$k" "$v"; done <"$W/p"
  row "$l" apache_modules "$(docker exec $N-a apache2ctl -M 2>/dev/null | grep -oE '(php|include|cgi|cgid)_module' | sort | paste -sd, -)"
  row "$l" "ErrorDocument lines, Apache config" "$(docker exec $N-a sh -c "grep -RhsE '^[[:space:]]*ErrorDocument' /etc/apache2/*-enabled /etc/apache2/apache2.conf | sort -u | paste -sd';' -")"
  row "$l" "ErrorDocument lines, .htaccess files" "$(docker exec $N-a sh -c "find $H -name .htaccess -exec grep -hE '^[[:space:]]*ErrorDocument' {} + | sort -u | paste -sd';' -")"
  row "$l" "files that call virtual()" "$(docker exec $N-a sh -c "grep -RlE --include='*.php' '(^|[^_a-zA-Z>:\$])virtual[[:space:]]*\(' $H | wc -l")"
  row "$l" "character set SPIP asks for" "$(sql "select concat(nom,'=',valeur) from spip_meta where nom in ('charset','charset_sql_connexion','charset_sql_base') order by nom" | paste -sd, -)"
  row "$l" db_server_charset "$(sql "select @@character_set_server")"
  row "$l" home_page "$(curl -s -o /dev/null -w '%{http_code}' $U/)"
  row "$l" login_page "$(curl -s -L -o /dev/null -w '%{http_code}' $U/ecrire/)"
  row "$l" spip_version "$(sql "select valeur from spip_meta where nom='version_installee'")"
  row "$l" article "$(curl -s "$U/spip.php?article9001&var_mode=recalcul" | grep -c 'Lab article' | sed 's/^0$/not shown/;s/^[1-9].*/shown/')"
  row "$l" image_file "$(curl -s $U/IMG/lab.txt | head -c 50)"; }
start $IMG
sql "insert into spip_rubriques (id_rubrique,titre,statut,id_secteur) values (9001,'Lab','publie',9001); insert into spip_articles (id_article,titre,id_rubrique,id_secteur,statut,texte,date) values (9001,'Lab article',9001,9001,'publie','Lab text',now())"
docker exec $N-a sh -c "echo kept >$H/IMG/lab.txt; chown www-data $H/IMG/lab.txt"
look "published image"

echo "== 3. The README steps: their Dockerfile with a new first line, then the same site on it"
cd "$W"
retry git clone -q --depth 1 https://github.com/ipeos-and-co/docker-spip
git -C docker-spip log -1 --format='docker-spip at %H %cI' | tee -a "$OUT/images.txt"
cd docker-spip; head -1 4.4/Dockerfile
sed -i "1s/.*/FROM ${NEWBASE}/" 4.4/Dockerfile
git diff --stat; git diff >"$OUT/dockerfile.diff"
if docker build --no-cache -t spip:php-8.4.29 4.4 >"$W/b" 2>&1; then
  row "rebuilt" build ok
else row "rebuilt" build failed; tail -40 "$W/b"; exit 1; fi
cd "$LAB_DIR"
start spip:php-8.4.29 && look "rebuilt"
comm -3 <(docker run --rm --entrypoint php $IMG -m | sort -u) <(docker run --rm --entrypoint php spip:php-8.4.29 -m | sort -u) >"$OUT/php-modules.diff"
row "rebuilt" "php modules that differ" "$(grep -c . "$OUT/php-modules.diff" || true)"
echo "-- container log:"; docker logs $N-a 2>&1 | tail -15
rm -rf "$W" 2>/dev/null || true; date -u +"end %FT%TZ"; sha256sum "$R"
