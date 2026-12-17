#!/usr/bin/env bash
# Does the official PHP Docker image, as it comes, meet any condition of the five critical fixes of 17 December 2026?
# Reads settings only. There is no exploit code here. Needs Docker and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
OLD=${OLD:-"8.2.36 8.3.37 8.4.28 8.5.13 8.6.0"}
NEW=${NEW:-"8.2.37 8.3.38 8.4.29 8.5.14 8.6.1"}
N=phplab; R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -f $(docker ps -aq --filter name=$N-) >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean; docker network create $N >/dev/null
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
have() { docker pull -q "$1" >/dev/null 2>"$OUT/pull-error.txt" && docker image inspect -f '{{index .RepoTags 0}} {{index .RepoDigests 0}} created {{.Created}}' "$1" >>"$OUT/images.txt"; }
get() { # url -> probe output, waits for the server
  for _ in $(seq 60); do curl -fsS "$1" 2>/dev/null && return 0; sleep 1; done; echo "no answer from $1"; return 1; }
probe() { # label, container, file
  while IFS=$'\t' read -r k v; do row "$1" "$k" "$v"; done <"$2"; }
apache() { # label, image, extra docker args...
  local l=$1 i=$2; shift 2
  docker run -d --name $N-a -p 127.0.0.1:8081:80 -v "$PWD/probe.php:/var/www/html/probe.php:ro" "$@" "$i" >/dev/null
  get http://127.0.0.1:8081/probe.php >"$OUT/t"; probe "$l" "$OUT/t"
  row "$l" apache_modules "$(docker exec $N-a apache2ctl -M 2>/dev/null | grep -oE '(php|include)_module' | sort | paste -sd, -)"
  row "$l" ErrorDocument_lines "$(docker exec $N-a sh -c "grep -RhsE '^[[:space:]]*ErrorDocument' /etc/apache2/*-enabled /etc/apache2/apache2.conf | sort -u | wc -l")"
  docker rm -f $N-a >/dev/null; }
fpm() {
  local l=$1 i=$2; shift 2
  docker run -d --name $N-f --network $N --network-alias fpm -v "$PWD/probe.php:/var/www/html/probe.php:ro" "$@" "$i" >/dev/null
  docker run -d --name $N-n --network $N -p 127.0.0.1:8082:80 -v "$PWD/nginx.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.30-alpine >/dev/null
  get http://127.0.0.1:8082/ >"$OUT/t"; probe "$l" "$OUT/t"
  docker rm -f $N-f $N-n >/dev/null; }

echo "== 1. Defaults, read through the web server"
for v in $OLD $NEW; do for s in fpm apache; do
  if have "php:$v-$s"; then row "image php:$v-$s" on_docker_hub yes; $s "default php:$v-$s" "php:$v-$s"
  else row "image php:$v-$s" on_docker_hub "no"; cat "$OUT/pull-error.txt"; fi
done; done
date -u +"hub checked %FT%TZ"

echo "== 2. Controls: does the probe see each condition when it IS there? (8.5.13)"
printf 'FROM php:8.5.13-apache\nRUN apt-get update -qq && apt-get install -y -qq locales >/dev/null && echo "zh_CN.GBK GBK" >> /etc/locale.gen && locale-gen >/dev/null && a2enmod include >/dev/null && echo "ErrorDocument 400 /error.php" > /etc/apache2/conf-enabled/err.conf && echo "opcache.jit=tracing" > /usr/local/etc/php/conf.d/jit.ini\n' | docker build -q -t $N-control - >/dev/null
apache "control, all conditions set" $N-control -e LC_ALL=zh_CN.GBK

echo "== 3. MySQL connection character set"
for v in 8.5.13 8.5.14; do
  have "php:$v-cli" || { row "image php:$v-cli" on_docker_hub no; continue; }
  printf "FROM php:$v-cli\nRUN docker-php-ext-install mysqli pdo_mysql >/dev/null 2>&1\n" | docker build -q -t $N-my:$v - >/dev/null
done
have mysql:8.4
for cs in default gb18030; do
  a=(); [ $cs = default ] || a=(--character-set-server=$cs)
  docker run -d --name $N-db --network $N --network-alias db -e MYSQL_ROOT_PASSWORD=lab mysql:8.4 "${a[@]}" >/dev/null
  for _ in $(seq 90); do docker exec $N-db mysql -h127.0.0.1 -uroot -plab -e 'select 1' >/dev/null 2>&1 && break; sleep 1; done
  for v in 8.5.13 8.5.14; do docker image inspect $N-my:$v >/dev/null 2>&1 || continue
    docker run --rm --network $N -e DB_HOST=db -e DB_PASS=lab -v "$PWD/charset.php:/c.php:ro" $N-my:$v php /c.php >"$OUT/t"
    probe "php $v, mysql 8.4 server charset $cs" "$OUT/t"
  done; docker rm -f $N-db >/dev/null
done

echo "== 4. What else does the upgrade change? Settings, extensions and functions, old vs new"
set -- $NEW
for o in $OLD; do n=$1; shift
  docker image inspect php:$n-fpm >/dev/null 2>&1 || { row "diff $o to $n" compared no; continue; }
  for v in $o $n; do docker run --rm php:$v-fpm php -r 'foreach (ini_get_all(null,false) as $k=>$x) echo "ini $k=",var_export($x,true),"\n"; foreach (get_loaded_extensions() as $e) echo "ext $e\n"; foreach (get_defined_functions()["internal"] as $f) echo "fn $f\n";' | sort >"$OUT/surface-$v.txt"; done
  diff "$OUT/surface-$o.txt" "$OUT/surface-$n.txt" >"$OUT/surface-diff-$o-$n.txt" || true
  row "diff $o to $n" settings_extensions_functions_lines "$(wc -l <"$OUT/surface-$o.txt")"
  row "diff $o to $n" lines_that_differ "$(grep -c '^[<>]' "$OUT/surface-diff-$o-$n.txt" || true)"
done
rm -f "$OUT/t" "$OUT/pull-error.txt" "$OUT"/surface-8*.txt
date -u +"end %FT%TZ"; sha256sum "$R"
