#!/usr/bin/env bash
# Do WordPress, Nextcloud, Drupal and other official app images built on PHP switch on a setting that the five
# critical PHP fixes of 17 December 2026 depend on, and do they already ship a fixed PHP?
# Reads settings only. There is no exploit code here. Needs Docker and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
# Apache images, then FPM images. A tag that doesn't exist is recorded as missing, a pull that fails stops the lab.
APACHE=${APACHE:-"wordpress:latest nextcloud:latest nextcloud:34-apache nextcloud:33-apache drupal:latest joomla:latest phpmyadmin:latest matomo:latest mediawiki:latest friendica:latest yourls:latest backdrop:latest postfixadmin:latest monica:latest"}
FPM=${FPM:-"wordpress:fpm nextcloud:fpm drupal:fpm joomla:fpm phpmyadmin:fpm matomo:fpm friendica:fpm joomla:php8.4-fpm"}
N=phpapps; R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"; : >"$OUT/virtual-calls.txt"; : >"$OUT/jit-lines.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $(docker ps -aq --filter name=$N-) >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean; docker network create $N >/dev/null
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { # 0 = pulled, 1 = the registry says this tag doesn't exist. Anything else stops the lab.
  local t e; for t in 1 2 3 4 5; do
    e=$(docker pull -q "$1" 2>&1 >/dev/null) && break
    grep -qiE 'manifest unknown|not found' <<<"$e" && { row "$1" tag "does not exist"; return 1; }
    [ $t = 5 ] && { echo "could not pull $1: $e"; exit 1; }; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"
  row "$1" image_built "$(docker image inspect -f '{{.Created}}' "$1" | cut -c1-16)"; }
up() { # wait until the web server answers anything at all; fails if the container stops
  for _ in $(seq "${2:-90}"); do
    [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$1")" != 000 ] && return 0
    [ "$(docker inspect -f '{{.State.Running}}' $N-a 2>/dev/null)" = true ] || return 1; sleep 1; done; return 1; }
fixed() { case $1 in 8.2.*) m=37;; 8.3.*) m=38;; 8.4.*) m=29;; 8.5.*) m=14;; 8.6.*) m=1;; *) echo "no fix for this branch"; return;; esac
  [ "${1##*.}" -ge $m ] && echo yes || echo no; }
record() { # label, probe output
  local k v; grep -q '^version' "$2" || { row "$1" probe "not readable"; head -c 300 "$2"; return 0; }
  while IFS=$'\t' read -r k v; do case $k in env_*|default_charset|thread_safe) ;; *) row "$1" "$k" "$v";; esac; done <"$2"
  row "$1" php_has_the_fixes "$(fixed "$(awk -F'\t' '$1=="version"{print $2}' "$2")")"; }
cli() { # the check a reader can run without putting a file on the site
  row "$1" one_line_check "$(docker exec "$2" php -d opcache.enable_cli=1 -r 'echo PHP_VERSION, " JIT ", (opcache_get_status(false)["jit"]["on"] ?? false) ? "on" : "off";' 2>/dev/null || echo "failed")"; }
app_files() { # label, container, folder: things the app itself ships
  row "$1" ErrorDocument_in_htaccess "$(docker exec "$2" sh -c "find -L $3 -name .htaccess -exec grep -hE '^[[:space:]]*ErrorDocument' {} + 2>/dev/null | sed 's/^ *//' | sort -u" | paste -sd'|' -)"
  docker exec "$2" sh -c "grep -rnE --include=*.php --include=*.inc '(^|[^A-Za-z0-9_>:\$])virtual[[:space:]]*\(' $3 2>/dev/null | grep -vE 'function +virtual'" >"$OUT/v" || true
  row "$1" lines_calling_virtual "$(wc -l <"$OUT/v")"; sed "s|^|$1\t|" "$OUT/v" | cut -c1-300 >>"$OUT/virtual-calls.txt"; }
apache() { # label, image, extra docker args...
  local l=$1 i=$2 how="its own entrypoint" root port; shift 2
  port=$(docker run --rm --entrypoint sh "$i" -c 'cat /etc/apache2/ports.conf' | awk '$1=="Listen"{print $2; exit}' | grep -oE '[0-9]+$' || true); port=${port:-80}
  docker run -d --name $N-a --network $N -p 127.0.0.1:8081:$port "$@" "$i" >/dev/null
  if ! up http://127.0.0.1:8081/; then
    echo "-- $l didn't start by itself, last lines:"; docker logs --tail 4 $N-a 2>&1 || true; docker rm -fv $N-a >/dev/null
    how="web server only (the app wants a database first)"
    docker run -d --name $N-a --network $N -p 127.0.0.1:8081:$port --entrypoint apache2-foreground "$@" "$i" >/dev/null
    up http://127.0.0.1:8081/ 30 || { row "$l" started "no"; docker logs --tail 5 $N-a; docker rm -fv $N-a >/dev/null; return 0; }
  fi
  sleep "${SETTLE:-3}"; row "$l" started "$how"
  root=$(docker exec $N-a sh -c '. /etc/apache2/envvars 2>/dev/null; r=$(grep -RhoE "^[[:space:]]*DocumentRoot[[:space:]]+[^[:space:]]+" /etc/apache2/sites-enabled | head -1 | awk "{print \$2}" | tr -d "\""); eval echo "$r"')
  row "$l" document_root "$root"
  # Through an alias outside the app's folder, so the app's own rewrite rules can't hide it.
  docker exec -u 0 $N-a sh -c 'mkdir -p /opt/lab && printf "Alias /lab-probe /opt/lab\n<Directory /opt/lab>\nRequire all granted\n</Directory>\n" >/etc/apache2/conf-enabled/zz-lab.conf'
  docker cp -q probe.php $N-a:/opt/lab/probe.php; docker exec -u 0 $N-a chmod 644 /opt/lab/probe.php
  docker exec -u 0 $N-a apache2ctl -k graceful >/dev/null 2>&1 || true; sleep 3
  curl -s --max-time 20 http://127.0.0.1:8081/lab-probe/probe.php >"$OUT/t" || true; record "$l" "$OUT/t"; cli "$l" $N-a
  row "$l" apache_modules "$(docker exec $N-a apache2ctl -M 2>/dev/null | grep -oE '(php|include)_module' | sort | paste -sd, -)"
  row "$l" ErrorDocument_in_apache_config "$(docker exec $N-a sh -c "grep -RhsE '^[[:space:]]*ErrorDocument' /etc/apache2/*-enabled /etc/apache2/apache2.conf | sed 's/^ *//' | sort -u" | paste -sd'|' -)"
  app_files "$l" $N-a "$root"
  docker rm -fv $N-a >/dev/null; }
fpm() {
  local l=$1 i=$2 how="its own entrypoint"; shift 2
  docker run -d --name $N-a --network $N --network-alias fpm "$@" "$i" >/dev/null; sleep 20
  local procs; procs=$(docker exec $N-a sh -c 'cat /proc/[0-9]*/comm' 2>/dev/null || true)
  if [ "$(docker inspect -f '{{.State.Running}}' $N-a)" != true ] || ! grep -q php-fpm <<<"$procs"; then
    docker rm -fv $N-a >/dev/null; how="web server only (the app wants a database first)"
    docker run -d --name $N-a --network $N --network-alias fpm --entrypoint php-fpm "$@" "$i" >/dev/null; sleep 5; fi
  row "$l" started "$how"
  [ "$(docker inspect -f '{{.State.Running}}' $N-a)" = true ] || { row "$l" probe "web server didn't start"; row "$l" version "$(docker run --rm --entrypoint php "$i" -r 'echo PHP_VERSION;' 2>/dev/null || echo unknown)"; docker rm -fv $N-a >/dev/null; return 0; }
  docker exec -u 0 $N-a mkdir -p /var/www/html; docker cp -q probe.php $N-a:/var/www/html/probe.php; docker exec -u 0 $N-a chmod 644 /var/www/html/probe.php
  docker run -d --name $N-n --network $N -p 127.0.0.1:8082:80 -v "$PWD/nginx.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.30-alpine >/dev/null
  for _ in $(seq 30); do curl -fsS http://127.0.0.1:8082/ >"$OUT/t" 2>/dev/null && break; sleep 1; done; record "$l" "$OUT/t"; cli "$l" $N-a
  docker rm -fv $N-a $N-n >/dev/null; }

echo "== 1. Control: does the check see each condition when it IS there? (8.5.14)"
docker build -q -t $N-control - >/dev/null <<'D'
FROM php:8.5.14-apache
RUN a2enmod include >/dev/null && echo "opcache.jit=tracing" > /usr/local/etc/php/conf.d/jit.ini && echo "opcache.jit_buffer_size=8M" >> /usr/local/etc/php/conf.d/jit.ini
RUN echo "ErrorDocument 400 /error.php" > /var/www/html/.htaccess && echo "ErrorDocument 500 /error.php" > /etc/apache2/conf-enabled/err.conf
RUN printf '<?php\nvirtual("/part.php");\n$x->virtual(1);\n' > /var/www/html/index.php
D
apache "control: everything on" $N-control
pull php:8.5.14-apache; apache "control: plain php:8.5.14-apache" php:8.5.14-apache

echo "== 2. App images with Apache, as they come"
for i in $APACHE; do pull "$i" || continue; apache "$i" "$i"; case $i in nextcloud:*|friendica:*|wordpress:latest) continue;; esac; docker rmi -f "$i" >/dev/null 2>&1 || true; done
date -u +"apache images done %FT%TZ"

echo "== 3. App images with FPM, nginx in front"
for i in $FPM; do pull "$i" || continue; fpm "$i" "$i"; docker rmi -f "$i" >/dev/null 2>&1 || true; done

echo "== 4. Nextcloud installed, and Nextcloud and Friendica with the JIT switched off"
SETTLE=60 apache "nextcloud:latest, installed (SQLite)" nextcloud:latest -e SQLITE_DATABASE=nc -e NEXTCLOUD_ADMIN_USER=admin -e NEXTCLOUD_ADMIN_PASSWORD=lab-only-Pass1 -e NEXTCLOUD_TRUSTED_DOMAINS=127.0.0.1
echo "opcache.jit=disable" >"$OUT/zz-jit-off.ini"; chmod 644 "$OUT/zz-jit-off.ini"
apache "nextcloud:latest with zz-jit-off.ini" nextcloud:latest -v "$OUT/zz-jit-off.ini:/usr/local/etc/php/conf.d/zz-jit-off.ini:ro"
apache "friendica:latest with zz-jit-off.ini" friendica:latest -v "$OUT/zz-jit-off.ini:/usr/local/etc/php/conf.d/zz-jit-off.ini:ro"
echo "-- the same on a container that already runs, without recreating it: copy the file in, restart"
jit_off_in_place() { # label, image, extra docker args...
  local l=$1 i=$2 u=http://127.0.0.1:8081/; shift 2
  docker run -d --name $N-a --network $N -p 127.0.0.1:8081:80 "$@" "$i" >/dev/null; up $u; sleep 60
  docker exec -u 0 $N-a sh -c 'mkdir -p /opt/lab && printf "Alias /lab-probe /opt/lab\n<Directory /opt/lab>\nRequire all granted\n</Directory>\n" >/etc/apache2/conf-enabled/zz-lab.conf'
  docker cp -q probe.php $N-a:/opt/lab/probe.php; docker exec -u 0 $N-a chmod 644 /opt/lab/probe.php; docker restart $N-a >/dev/null; up $u; sleep 5
  row "$l" jit_before "$(curl -s ${u}lab-probe/probe.php | awk -F'\t' '$1=="jit"{print $2}')"
  [ "${i%%:*}" != nextcloud ] || row "$l" installed_before "$(docker exec -u www-data $N-a php occ status 2>/dev/null | grep -o 'installed: .*')"
  docker cp "$OUT/zz-jit-off.ini" $N-a:/usr/local/etc/php/conf.d/; docker restart $N-a; up $u; sleep 5
  row "$l" jit_after "$(curl -s ${u}lab-probe/probe.php | awk -F'\t' '$1=="jit"{print $2}')"; cli "$l, after" $N-a
  [ "${i%%:*}" != nextcloud ] || row "$l" installed_after "$(docker exec -u www-data $N-a php occ status 2>/dev/null | grep -o 'installed: .*')"
  docker rm -fv $N-a >/dev/null; }
jit_off_in_place "nextcloud:latest, installed, file copied in" nextcloud:latest -e SQLITE_DATABASE=nc -e NEXTCLOUD_ADMIN_USER=admin -e NEXTCLOUD_ADMIN_PASSWORD=lab-only-Pass1 -e NEXTCLOUD_TRUSTED_DOMAINS=127.0.0.1
jit_off_in_place "friendica:latest, file copied in" friendica:latest
for i in nextcloud:latest friendica:latest; do echo "-- where $i sets it:"; docker run --rm --entrypoint sh $i -c 'grep -rnE "^ *opcache.jit" /usr/local/etc/php/' | sed "s|^|$i |" | tee -a "$OUT/jit-lines.txt"; done

echo "== 5. WordPress on a MySQL server whose default is gb18030"
pull mysql:8.4
for cs in default gb18030; do a=(); [ $cs = default ] || a=(--character-set-server=$cs)
  docker run -d --name $N-db --network $N --network-alias db -e MYSQL_ROOT_PASSWORD=lab -e MYSQL_DATABASE=wp mysql:8.4 "${a[@]}" >/dev/null
  for _ in $(seq 90); do docker exec $N-db mysql -h127.0.0.1 -uroot -plab -e 'select 1 from dual' wp >/dev/null 2>&1 && break; sleep 1; done
  docker run -d --name $N-a --network $N -p 127.0.0.1:8081:80 -e WORDPRESS_DB_HOST=db -e WORDPRESS_DB_USER=root -e WORDPRESS_DB_PASSWORD=lab -e WORDPRESS_DB_NAME=wp wordpress:latest >/dev/null
  up http://127.0.0.1:8081/; sleep 3
  row "wordpress:latest, MySQL 8.4 server charset $cs" connection_charset "$(docker exec $N-a php -d display_errors=0 -r 'define("WP_INSTALLING",true); $_SERVER["HTTP_HOST"]="127.0.0.1"; require "/var/www/html/wp-load.php"; echo "[",$wpdb->get_var("SELECT CONCAT(@@character_set_client,0x20,@@character_set_server)"),"]";' 2>/dev/null | grep -oE '\[[a-z0-9 ]*\]' | tail -1)"
  docker rm -fv $N-a $N-db >/dev/null; done
rm -f "$OUT/t" "$OUT/v"; date -u +"end %FT%TZ"; sha256sum "$R"
