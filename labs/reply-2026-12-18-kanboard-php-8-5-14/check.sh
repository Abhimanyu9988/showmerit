#!/usr/bin/env bash
# Kanboard's Docker image and the PHP fixes of 17 December 2026: versions, settings, and two ways to get a fixed PHP.
# Reads settings only. There is no exploit code here. Needs Docker, git and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
TAG=${TAG:-v1.2.59}; IMG=kanboard/kanboard:$TAG; N=kbphp; R=$OUT/results.tsv; U=http://127.0.0.1:8090; W=$(mktemp -d)
: >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $N-a >/dev/null 2>&1 || true; docker volume rm $N-data >/dev/null 2>&1 || true; }
trap clean EXIT; clean
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && { echo "could not pull $1"; exit 1; }; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }
up() { for _ in $(seq 60); do [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 $U/login)" = 200 ] && return 0; sleep 1; done; docker logs --tail 20 $N-a; return 1; }
start() { docker rm -f $N-a >/dev/null 2>&1 || true; docker run -d --name $N-a -p 127.0.0.1:8090:80 "${@:2}" "$1" >/dev/null; up; }
rpc() { curl -s -u admin:admin -H 'Content-Type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$1\",\"params\":$2}" $U/jsonrpc.php; }
probe() { # label: what the web server's PHP says, not the command line. nginx here serves only a few PHP files by name,
  # so the probe takes the place of healthcheck.php for one request, in this throwaway container.
  docker exec -u 0 $N-a cp /var/www/app/healthcheck.php /tmp/h.php
  docker cp -q probe.php $N-a:/var/www/app/healthcheck.php; docker exec -u 0 $N-a chmod 644 /var/www/app/healthcheck.php
  docker restart $N-a >/dev/null; up; curl -s --max-time 20 $U/healthcheck.php >"$W/p" || true
  docker exec -u 0 $N-a cp /tmp/h.php /var/www/app/healthcheck.php; docker restart $N-a >/dev/null; up
  grep -q '^version' "$W/p" || { row "$1" probe "not readable through the web server"; head -c 400 "$W/p"; return 0; }
  while IFS=$'\t' read -r k v; do row "$1" "$k" "$v"; done <"$W/p"; }

echo "== 1. $IMG as it comes"
pull "$IMG"; start "$IMG" -v $N-data:/var/www/app/data
row "$TAG" alpine "$(docker exec $N-a cat /etc/alpine-release)"
row "$TAG" php_cli "$(docker exec $N-a php -r 'echo PHP_VERSION;')"
row "$TAG" processes "$(docker exec $N-a sh -c 'cat /proc/[0-9]*/comm' | grep -oE 'httpd|apache2|nginx|php-fpm[0-9]*' | sort -u | paste -sd, -)"
probe "$TAG"
echo "-- jit lines in the PHP config:"; docker exec $N-a sh -c 'grep -rnE "opcache|clear_env|request_terminate" /etc/php*/ | grep -v ":;"' || true
docker cp -q $N-a:/var/www/app "$W/app"
row "$TAG" lines_calling_virtual "$(grep -rnE --include=*.php '(^|[^A-Za-z0-9_>:$])virtual[[:space:]]*\(' "$W/app" | grep -vcE 'function +virtual' || true)"
echo "-- local.ini and php-fpm.conf:"; docker exec $N-a sh -c 'cat /etc/php85/conf.d/local.ini; echo ----; cat /etc/php85/php-fpm.conf' | tee "$OUT/php-config.txt"
echo "-- character set in the database driver and its setting:"; { sed -n 70,95p "$W/app/libs/picodb/lib/PicoDb/Driver/Mysql.php"; grep -rnE "'charset'" "$W/app/app" "$W/app/libs/picodb" | sed "s|$W/app/||"; } | tee "$OUT/mysql-driver.txt" || true
echo "-- where the app sets its MySQL character set:"; grep -rnE --include=*.php "charset=|SET NAMES|utf8mb4|MYSQL_ATTR_INIT" "$W/app" | sed "s|$W/app/||" | grep -iE 'mysql|charset=' | cut -c1-220 | head -20 | tee "$OUT/mysql-charset-lines.txt" || true
row "$TAG" create_project "$(rpc createMyPrivateProject '["lab"]')"

echo "-- JIT off, two ways: a mounted file, and a file copied into the running container"
echo "opcache.jit=disable" >"$OUT/zz-jit-off.ini"; chmod 644 "$OUT/zz-jit-off.ini"
docker cp -q "$OUT/zz-jit-off.ini" $N-a:/etc/php85/conf.d/; docker restart $N-a >/dev/null; up; probe "$TAG, zz-jit-off.ini copied in"
rpc getMyProjects '[]' | grep -q '"name":"lab"' && row "$TAG, zz-jit-off.ini copied in" project_still_there yes || row "$TAG, zz-jit-off.ini copied in" project_still_there no
start "$IMG" -v $N-data:/var/www/app/data -v "$OUT/zz-jit-off.ini:/etc/php85/conf.d/zz-jit-off.ini:ro"; probe "$TAG, zz-jit-off.ini mounted"

echo "== 2. php85 in each Alpine branch today"
for v in 3.22 3.23 3.24 3.25 edge; do docker pull -q alpine:$v >/dev/null 2>&1 || { row "alpine $v" php85 "no such image"; continue; }
  docker run --rm alpine:$v sh -c 'apk update -q; apk search -x php85 php84' >"$W/s" || true; row "alpine $v" php_packages "$(sort "$W/s" | paste -sd, -)"; done

echo "== 3a. The same image with apk upgrade"
printf 'FROM %s\nUSER root\nRUN apk upgrade --no-cache\n' "$IMG" | docker build --no-cache -q -t $N-upgraded - >/dev/null
row "apk upgrade" php_cli "$(docker run --rm --entrypoint php $N-upgraded -r 'echo PHP_VERSION;')"

echo "== 3b. The project's own Dockerfile at $TAG, only the Alpine version changed"
git clone -q --depth 1 -b "$TAG" https://github.com/kanboard/kanboard "$W/src"
cp "$W/src/Dockerfile" "$OUT/Dockerfile.before"; sed -E -i 's/^(FROM .*alpine:)3\.24([^ ]*)/\13.25/' "$W/src/Dockerfile"; diff "$OUT/Dockerfile.before" "$W/src/Dockerfile" | tee "$OUT/dockerfile.diff" || true
if docker build --no-cache -t $N-325 --build-arg VERSION="$TAG" "$W/src" >"$W/b" 2>&1; then
  row "on Alpine 3.25" build ok
  start $N-325 -v $N-data:/var/www/app/data && row "on Alpine 3.25" login_page 200 || row "on Alpine 3.25" login_page failed
  row "on Alpine 3.25" alpine "$(docker exec $N-a cat /etc/alpine-release)"; probe "on Alpine 3.25"
  rpc getMyProjects '[]' >"$W/j"; row "on Alpine 3.25" project_still_there "$(grep -q '"name":"lab"' "$W/j" && echo yes || { echo no; head -c 300 "$W/j" >&2; })"
  echo "-- container log:"; docker logs $N-a 2>&1 | tail -15
else row "on Alpine 3.25" build failed; tail -30 "$W/b"; fi
rm -rf "$W" 2>/dev/null || true; date -u +"end %FT%TZ"; sha256sum "$R"
