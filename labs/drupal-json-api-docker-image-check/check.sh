#!/usr/bin/env bash
# Drupal core SA-CORE-2026-020 (CVE-2026-154269, JSON:API): do the official Docker images have the fix, is the module
# on after a normal install, and which ways of updating a container really change Drupal's code?
# Fixed versions: 12.0.1, 11.5.1, 11.4.15, 10.6.24. Reads version numbers and settings, and opens /jsonapi as any
# visitor would. Nothing here triggers the bug. Needs Docker and curl. No cloud account, $0.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
I=$OUT/images.tsv; M=$OUT/default-modules.tsv; V=$OUT/container-updates.tsv; C=$OUT/composer.tsv; W=$(mktemp -d); chmod 755 "$W"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'; docker compose version

VER='include "/opt/drupal/web/core/lib/Drupal.php"; echo Drupal::VERSION;'
verdict() { local a b c; IFS=. read -r a b c <<<"${1%%-*}"; case "$a.$b" in
  12.0) [ "$c" -ge 1 ] && echo fixed || echo AFFECTED;; 11.5) [ "$c" -ge 1 ] && echo fixed || echo AFFECTED;;
  11.4) [ "$c" -ge 15 ] && echo fixed || echo AFFECTED;; 10.6) [ "$c" -ge 24 ] && echo fixed || echo AFFECTED;;
  11.[0-3]|10.[0-5]|8.*|9.*) echo "AFFECTED, branch gets no fix";; *) echo look-by-hand;; esac; }
pull() { local t; for t in 1 2 3; do timeout 400 docker pull -q "$1" >"$W/pull" 2>&1 && return 0; grep -qiE 'not found|unknown|denied' "$W/pull" && return 1; sleep $((t*8)); done; return 1; }
row() { local f=$1; shift; (IFS=$'\t'; echo "$*") | tee -a "$f"; }
version() { docker run --rm --pull never --entrypoint php "$1" -r "$VER" 2>/dev/null; }

echo "== 1. Which Drupal is in the official image tags today?"
row "$I" tag drupal verdict created digest
for t in latest 12 12.0 12.0.1 11 11.5 11.5.1 11.5.0 11.4 11.4.15 11.4.14 11.3 11.2 10 10.6 10.6.24 10.6.23 10.5 apache fpm fpm-alpine 11-fpm 11-fpm-alpine 10-fpm 10-fpm-alpine 10-apache; do
  i=drupal:$t
  if pull "$i"; then v=$(version "$i"); row "$I" "$i" "${v:--}" "$(verdict "${v:-0.0.0}")" "$(docker image inspect -f '{{.Created}}' "$i" | cut -c1-19)" "$(docker image inspect -f '{{index .RepoDigests 0}}' "$i" | cut -d@ -f2)"
  else row "$I" "$i" - "not pulled: $(tail -1 "$W/pull" | cut -c1-90)" - -; fi
done
i=public.ecr.aws/docker/library/drupal:latest; pull $i && { v=$(version $i); row "$I" "$i" "$v" "$(verdict "$v")" "$(docker image inspect -f '{{.Created}}' $i | cut -c1-19)" "$(docker image inspect -f '{{index .RepoDigests 0}}' $i | cut -d@ -f2)"; }

echo "== 2. Is JSON:API on after a normal install, and what does /jsonapi answer?"
cat >"$W/mod.php" <<'P'
<?php // usage: php mod.php status|install|uninstall   (run in the web folder)
use Drupal\Core\DrupalKernel; use Symfony\Component\HttpFoundation\Request;
chdir('/opt/drupal/web'); $a = require 'autoload.php'; $r = Request::create('http://localhost/');
$k = DrupalKernel::createFromRequest($r, $a, 'prod'); $k->boot(); $k->preHandle($r); $c = $k->getContainer();
if ($argv[1] === 'install') $c->get('module_installer')->install(['jsonapi']);
if ($argv[1] === 'uninstall') $c->get('module_installer')->uninstall(['jsonapi']);
$k->invalidateContainer(); $k->rebuildContainer();
echo \Drupal::moduleHandler()->moduleExists('jsonapi') ? 'on' : 'off';
P
chmod 644 "$W/mod.php"
code() { curl -s -o /dev/null -m 60 -w '%{http_code}' "http://127.0.0.1:8088$1"; }
x() { docker exec -u www-data -w /opt/drupal/web site "$@"; }
row "$M" image drupal "install profile" "JSON:API after install" "/ answers" "/jsonapi answers" "after switching it on" "after uninstalling it"
for t in 12.0 11.5 11.4 10.6; do for p in standard minimal demo_umami; do
  docker rm -f site >/dev/null 2>&1; docker run -d --name site -p 8088:80 -v "$W/mod.php:/mod.php:ro" "drupal:$t" >/dev/null
  x sh -c "if [ -f core/scripts/drupal ]; then php -d memory_limit=1G core/scripts/drupal install $p; else php -d memory_limit=1G ../vendor/bin/dr install $p; fi" >"$W/inst" 2>&1 || { echo "install said:"; tail -5 "$W/inst"; }
  s=$(x php /mod.php status 2>"$W/err" | tail -1); [ -n "$s" ] || tail -3 "$W/err"
  h=$(code /); j=$(code /jsonapi)
  on="$(x php /mod.php install 2>"$W/err" | tail -1), $(code /jsonapi)"; off="$(x php /mod.php uninstall 2>"$W/err" | tail -1), $(code /jsonapi)"
  row "$M" "drupal:$t" "$(x php -r "$VER")" $p "$s" "$h" "$j" "$on" "$off"
done; done; docker rm -f site >/dev/null 2>&1

echo "== 3. Which container updates change Drupal's code? (11.5.0 first, then the same setup with 11.5.1)"
row "$V" "what is kept in a volume" "before" "after the new image" "composer says" "composer audit names the CVE" "repair command in the container" "after it"
try() { # label, then compose volume lines
  local l=$1 fix=$2; shift 2; mkdir -p "$W/c"; { echo 'services:'; echo '  drupal:'; echo '    image: drupal:${TAG}'; [ $# -gt 0 ] && echo '    volumes:'; for v in "$@"; do echo "      - $v"; done; echo 'volumes:'; echo '  data:'; } >"$W/c/compose.yaml"
  local b a s u dc="docker compose -p t -f $W/c/compose.yaml"
  TAG=11.5.0 $dc up -d >/dev/null 2>&1; b=$(TAG=11.5.0 $dc exec -T drupal php -r "$VER")
  TAG=11.5.1 $dc pull -q >/dev/null 2>&1; TAG=11.5.1 $dc up -d >/dev/null 2>&1; a=$(TAG=11.5.1 $dc exec -T drupal php -r "$VER")
  s=$(TAG=11.5.1 $dc exec -T -w /opt/drupal drupal composer show drupal/core 2>/dev/null | awk '/^versions/{print $NF}')
  TAG=11.5.1 $dc exec -T -w /opt/drupal drupal composer audit --format=json >"$W/audit" 2>/dev/null; u=$(grep -q CVE-2026-154269 "$W/audit" && echo yes || echo no)
  local f=-; if [ "$fix" != - ]; then TAG=11.5.1 $dc exec -T -e COMPOSER_MEMORY_LIMIT=-1 -e COMPOSER_ALLOW_SUPERUSER=1 -w /opt/drupal drupal sh -c "$fix" >"$W/fix" 2>&1 || { echo "-- repair ended with an error:"; tail -8 "$W/fix"; }; f=$(TAG=11.5.1 $dc exec -T drupal php -r "$VER"); fi
  row "$V" "$l" "$b" "$a" "$s" "$u" "$fix" "$f"; TAG=11.5.1 $dc down -v >/dev/null 2>&1; }
pull drupal:11.5.0; pull drupal:11.5.1
try "nothing" -
try "modules, profiles, themes, sites (the example on Docker Hub)" - /var/www/html/modules /var/www/html/profiles /var/www/html/themes /var/www/html/sites
try "data:/var/www/html/sites" - data:/var/www/html/sites
try "data:/var/www/html" "composer reinstall drupal/core --no-interaction" data:/var/www/html
try "data:/opt/drupal" "composer update 'drupal/core-*' --with-all-dependencies --no-interaction" data:/opt/drupal

echo "== 4. Composer inside an older image: what does the update command give?"
row "$C" image "drupal before" "audit names the CVE" "after composer update drupal/core-*" "verdict"
for t in 12.0.0 11.5.0 11.4.14 11.3 10.6.23; do pull drupal:$t || { row "$C" "drupal:$t" - "not pulled" - -; continue; }
  docker rm -f old >/dev/null 2>&1; docker run -d --name old --entrypoint sleep drupal:$t 1200 >/dev/null; k() { docker exec -w /opt/drupal -e COMPOSER_ALLOW_SUPERUSER=1 -e COMPOSER_MEMORY_LIMIT=-1 old "$@"; }
  b=$(k php -r "$VER"); k composer audit --format=json >"$W/audit" 2>"$W/auderr"; u=$(grep -q CVE-2026-154269 "$W/audit" && echo yes || echo no)
  [ "$t" = 11.5.0 ] && { echo "-- the official entry, from composer audit on 11.5.0:"; grep -B6 -A8 CVE-2026-154269 "$W/audit" | head -20; }
  k composer update 'drupal/core-*' --with-all-dependencies --no-interaction >"$W/upd" 2>&1; e=$?; a=$(k php -r "$VER")
  [ $e -eq 0 ] || { echo "-- composer update on $t ended with $e:"; tail -15 "$W/upd" | cut -c1-160; }
  row "$C" "drupal:$t" "$b" "$u" "$a (exit $e)" "$(verdict "$a")"
  if [ $e -ne 0 ] && grep -q 'allow-plugins.symfony/runtime' "$W/upd"; then k composer config --no-plugins allow-plugins.symfony/runtime true; k composer update 'drupal/core-*' --with-all-dependencies --no-interaction >"$W/upd" 2>&1; e=$?; a=$(k php -r "$VER"); row "$C" "drupal:$t, symfony/runtime allowed first" "$b" "$u" "$a (exit $e)" "$(verdict "$a")"; fi
  k grep -E '"drupal/core-recommended"' composer.json; done; docker rm -f old >/dev/null 2>&1

echo "== 5. Drupal 10: a two-line Dockerfile on top of drupal:10"
T=$OUT/drupal-10.tsv; row "$T" image drupal verdict "audit names the CVE" "standard install, / answers" "JSON:API on"
printf "FROM drupal:10\nRUN composer update 'drupal/core-*' --with-all-dependencies --no-interaction\n" >"$W/Dockerfile"; cat "$W/Dockerfile"
docker build --pull --no-cache -t my-drupal:10 -f "$W/Dockerfile" "$W" >"$W/build" 2>&1 || tail -20 "$W/build"
for i in drupal:10 my-drupal:10; do v=$(version $i); docker run --rm --pull never -w /opt/drupal --entrypoint composer $i audit --format=json >"$W/audit" 2>/dev/null; u=$(grep -q CVE-2026-154269 "$W/audit" && echo yes || echo no)
  docker rm -f site >/dev/null 2>&1; docker run -d --name site --pull never -p 8088:80 -v "$W/mod.php:/mod.php:ro" $i >/dev/null; x php -d memory_limit=1G core/scripts/drupal install standard >"$W/inst" 2>&1 || tail -5 "$W/inst"
  row "$T" $i "$v" "$(verdict "$v")" "$u" "$(code /)" "$(x php /mod.php status 2>/dev/null | tail -1)"; done; docker rm -f site >/dev/null 2>&1

echo "== 6. A working site with /var/www/html in a volume: what does the repair keep?"
S=$OUT/repair-keeps.tsv; row "$S" "from, to" step "drupal in the code" "composer says" "/ answers" "own module folder" "uploaded file" "settings.php" "edited .htaccess" "edited robots.txt"
keeps() { local from=$1 to=$2 dc="docker compose -p k -f $W/k/compose.yaml"; mkdir -p "$W/k"
  printf 'services:\n  drupal:\n    image: drupal:${TAG}\n    ports: ["8088:80"]\n    volumes:\n      - data:/var/www/html\nvolumes:\n  data:\n' >"$W/k/compose.yaml"
  pull "drupal:$from"; pull "drupal:$to"; TAG=$from $dc up -d >/dev/null 2>&1
  e() { TAG=$T6 $dc exec -T -w /opt/drupal/web drupal "$@"; }; local T6=$from
  e sh -c 'if [ -f core/scripts/drupal ]; then runuser -u www-data -- php -d memory_limit=1G core/scripts/drupal install standard; else runuser -u www-data -- php -d memory_limit=1G ../vendor/bin/dr install standard; fi' >"$W/inst" 2>&1 || tail -5 "$W/inst"
  e sh -c 'mkdir -p modules/custom/mine && echo mine >modules/custom/mine/a.txt; echo up >sites/default/files/up.txt; echo "# my line" >>.htaccess; echo "# my line" >>robots.txt; sha256sum sites/default/settings.php >/tmp/s; cp /tmp/s /opt/drupal/web/sites/.sum'
  st() { row "$S" "$from, $to" "$1" "$(e php -r "$VER")" "$(e sh -c 'cd /opt/drupal && composer show drupal/core 2>/dev/null' | awk '/^versions/{print $NF}')" "$(code /)" \
    "$(e sh -c 'test -f modules/custom/mine/a.txt && echo there || echo GONE')" "$(e sh -c 'test -f sites/default/files/up.txt && echo there || echo GONE')" \
    "$(e sh -c 'sha256sum -c sites/.sum >/dev/null 2>&1 && echo same || echo CHANGED')" "$(e sh -c 'grep -q "# my line" .htaccess && echo kept || echo OVERWRITTEN')" "$(e sh -c 'grep -q "# my line" robots.txt && echo kept || echo OVERWRITTEN')"; }
  st "installed"; TAG=$to $dc up -d >/dev/null 2>&1; T6=$to; sleep 3; st "new image"
  e sh -c 'cd /opt/drupal && COMPOSER_ALLOW_SUPERUSER=1 composer reinstall drupal/core --no-interaction' >"$W/fix" 2>&1 || { echo "-- reinstall ended with an error:"; tail -8 "$W/fix"; }; st "after composer reinstall drupal/core"
  echo "-- what reinstall printed:"; cut -c1-140 "$W/fix" | head -12
  TAG=$to $dc up -d --force-recreate >/dev/null 2>&1; sleep 3; st "container made again"; TAG=$to $dc down -v >/dev/null 2>&1; }
keeps 10.6.23 10.6.24; keeps 11.5.0 11.5.1; keeps 11.4.14 11.4.15; keeps 12.0.0 12.0.1

echo "== 7. The commands as the article prints them, on the same setup (11.5.0, then 11.5.1)"
R=$OUT/article-commands.tsv; row "$R" step "drupal in the code" "composer show" "composer audit names the CVE" "edit in .htaccess"
mkdir -p "$W/a"; printf 'services:\n  drupal:\n    image: drupal:${TAG}\n    volumes:\n      - data:/var/www/html\nvolumes:\n  data:\n' >"$W/a/compose.yaml"; cd "$W/a"
see() { docker compose exec -T -w /opt/drupal drupal composer audit --format=json >"$W/audit" 2>/dev/null
  row "$R" "$1" "$(docker compose exec -T drupal php -r 'include "/opt/drupal/web/core/lib/Drupal.php"; echo Drupal::VERSION;')" "$(docker compose exec -T -w /opt/drupal drupal composer show drupal/core 2>/dev/null | awk '/^versions/{print $NF}')" \
    "$(grep -q CVE-2026-154269 "$W/audit" && echo yes || echo no)" "$(docker compose exec -T drupal grep -q '# my line' /opt/drupal/web/.htaccess && echo there || echo gone)"; }
export TAG=11.5.0; docker compose up -d >/dev/null 2>&1; docker compose exec -T drupal sh -c 'echo "# my line" >>/opt/drupal/web/.htaccess'; see "old image"
export TAG=11.5.1; docker compose pull -q >/dev/null 2>&1; docker compose up -d >/dev/null 2>&1; see "new image"
docker compose cp drupal:/opt/drupal/web/.htaccess old.htaccess; docker compose cp drupal:/opt/drupal/web/robots.txt old.robots.txt
echo "copies: .htaccess with my line $(grep -c '# my line' old.htaccess), robots.txt lines $(wc -l <old.robots.txt)"
docker compose exec -T -e COMPOSER_ALLOW_SUPERUSER=1 -w /opt/drupal drupal composer reinstall drupal/core; echo "exit $?"; see "after the repair"
docker compose down -v >/dev/null 2>&1; unset TAG; cd /

rm -rf "$W"; date -u +"end %FT%TZ"
echo "== hash of results: $( (cut -f1-3,5 "$I"; cat "$M" "$V" "$C" "$T" "$S" "$R") | sha256sum | cut -c1-16)"
