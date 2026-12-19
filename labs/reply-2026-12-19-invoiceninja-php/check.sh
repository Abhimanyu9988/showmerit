#!/usr/bin/env bash
# Which PHP do Invoice Ninja's published images have, is the JIT on in the web process, does a one-line file turn it
# off, and does a build of their own Dockerfile today give a fixed PHP? Reads versions and settings only, no exploit
# code. Needs Docker, git, curl, jq. No cloud account. Question: github.com/invoiceninja/dockerfiles/issues/912
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
I=invoiceninja/invoiceninja-debian; N=ninja; R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $(docker ps -aq --filter name=$N-) >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean; docker network create $N >/dev/null
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && exit 1; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"
  row "$1" image_built "$(docker image inspect -f '{{.Created}}' "$1" | cut -c1-16)"; }
web() { # label, image, extra docker args: what the PHP web process says, through nginx
  local l=$1 i=$2 k v; shift 2
  docker run -d --name $N-a --network $N --network-alias fpm --entrypoint php-fpm "$@" "$i" >/dev/null; sleep 5
  docker exec -u 0 $N-a mkdir -p /var/www/html; docker cp -q probe.php $N-a:/var/www/html/probe.php; docker exec -u 0 $N-a chmod 644 /var/www/html/probe.php
  docker run -d --name $N-n --network $N -p 127.0.0.1:8082:80 -v "$PWD/nginx.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.30-alpine >/dev/null
  for _ in $(seq 30); do curl -fsS http://127.0.0.1:8082/ >"$OUT/t" 2>/dev/null && break; sleep 1; done
  grep -q '^version' "$OUT/t" || { row "$l" probe "not readable"; docker logs --tail 5 $N-a; }
  while IFS=$'\t' read -r k v; do case $k in version|sapi|jit|opcache.*) row "$l" "$k" "$v";; esac; done <"$OUT/t"
  row "$l" one_line_check "$(docker exec $N-a php -d opcache.enable_cli=1 -r 'echo PHP_VERSION, " JIT ", (opcache_get_status(false)["jit"]["on"] ?? false) ? "on" : "off";' 2>/dev/null || echo failed)"
  docker rm -fv $N-a $N-n >/dev/null; }

echo "== 0. Their repository today, and the tags on Docker Hub"
rm -rf /tmp/ninja-src; git clone -q --depth 1 https://github.com/invoiceninja/dockerfiles /tmp/ninja-src
git -C /tmp/ninja-src log -1 --format='repo %H %cI'; ls /tmp/ninja-src /tmp/ninja-src/debian
curl -fsS "https://hub.docker.com/v2/repositories/$I/tags?page_size=15" | jq -r '.results[]|[.name,.tag_last_pushed,.digest]|@tsv' | tee "$OUT/tags.txt"
curl -fsS "https://hub.docker.com/v2/repositories/invoiceninja/invoiceninja/tags?page_size=5" | jq -r '.results[]|["alpine repo",.name,.tag_last_pushed]|@tsv' | tee -a "$OUT/tags.txt" || true

echo "== 1. Controls: plain php:8.5.14-fpm (JIT off), and the same with the JIT on"
pull php:8.5.14-fpm; web "control: php:8.5.14-fpm" php:8.5.14-fpm
printf 'opcache.jit=tracing\nopcache.jit_buffer_size=8M\n' >"$OUT/jit-on.ini"; chmod 644 "$OUT/jit-on.ini"
web "control: php:8.5.14-fpm, JIT on" php:8.5.14-fpm -v "$OUT/jit-on.ini:/usr/local/etc/php/conf.d/jit-on.ini:ro"

echo "== 2. The published image"
pull $I:latest; web "$I:latest" $I:latest
docker run --rm --entrypoint sh $I:latest -c 'ls /usr/local/etc/php/conf.d; grep -rnE "^ *opcache\." /usr/local/etc/php/conf.d' | tee "$OUT/opcache-lines.txt"
echo "opcache.jit=disable" >"$OUT/zz-jit-off.ini"; chmod 644 "$OUT/zz-jit-off.ini"
web "$I:latest with zz-jit-off.ini" $I:latest -v "$OUT/zz-jit-off.ini:/usr/local/etc/php/conf.d/zz-jit-off.ini:ro"

echo "== 3. Their Dockerfile, built today"
docker build -q --pull -t $N-built /tmp/ninja-src/debian >/dev/null
row "their Dockerfile built today" image_built ok; web "their Dockerfile built today" $N-built
ver() { docker run --rm --entrypoint sh "$1" -c 'cat /var/www/html/VERSION.txt /var/www/*/VERSION.txt /app/VERSION.txt 2>/dev/null | head -1'; }
row "$I:latest" app_version "$(ver $I:latest)"; row "their Dockerfile built today" app_version "$(ver $N-built)"
echo "== 4. The way a reader would do it: their README's clone and Compose file, published image first, then rebuilt in place"
if git clone -q --depth 1 -b debian https://github.com/invoiceninja/dockerfiles /tmp/ninja-readme; then
  row "README clone, -b debian" branch "exists"; git -C /tmp/ninja-readme log -1 --format='debian branch %H %cI'
  echo "-- debian branch against main:"; diff -rq -x .git /tmp/ninja-readme /tmp/ninja-src || true
else row "README clone, -b debian" branch "does not exist"; cp -r /tmp/ninja-src /tmp/ninja-readme; fi
grep -n '^ARG PHP\|^FROM' /tmp/ninja-readme/debian/Dockerfile || true
cd /tmp/ninja-readme/debian; export COMPOSE_PROJECT_NAME=$N
dc() { docker compose --progress quiet "$@"; }
state() { # label: what the running site says
  local u; for _ in $(seq 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' "$(dc ps -q app)")" = healthy ] && break; sleep 5; done
  row "$1" app_health "$(docker inspect -f '{{.State.Health.Status}}' "$(dc ps -q app)")"
  row "$1" site_answers "$(curl -s --max-time 30 http://127.0.0.1/health)"
  row "$1" php_and_jit "$(dc exec -T app php -r 'echo PHP_VERSION, " JIT ", (opcache_get_status(false)["jit"]["on"] ?? false) ? "on" : "off";' 2>/dev/null)"
  row "$1" app_version "$(dc exec -T app cat VERSION.txt)"
  row "$1" users "$(dc exec -T mysql mysql -uninja -pninja ninja -N -e 'select count(*), min(email) from users' 2>/dev/null | tr '\t' ' ')"; }
dc pull -q; dc up -d --no-build >/dev/null; state "Compose, published image"
dc build --pull -q app >/dev/null; dc up -d >/dev/null; state "Compose, after build --pull and up -d"
cp "$OUT/zz-jit-off.ini" ./zz-jit-off.ini
printf 'services:\n  app:\n    volumes:\n      - ./zz-jit-off.ini:/usr/local/etc/php/conf.d/zz-jit-off.ini:ro\n' >docker-compose.override.yml
dc up -d >/dev/null; state "Compose, same image plus the JIT off file"
dc config --images | sort -u; dc down -v >/dev/null 2>&1 || true; cd - >/dev/null
rm -f "$OUT/t"; date -u +"end %FT%TZ"; sha256sum "$R"
