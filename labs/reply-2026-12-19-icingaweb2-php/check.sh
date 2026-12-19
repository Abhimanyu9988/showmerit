#!/usr/bin/env bash
# Icinga Web 2's Docker image and the PHP fixes of 17 December 2026: which PHP is in each tag, and does a four-line
# Dockerfile on top of 2.14.1 bring the fixed one without changing the app or losing data?
# Versions and settings only, no exploit code. Needs Docker and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
I=icinga/icingaweb2; NEW=icingaweb2-patched:2.14.1; N=icwlab; U=http://127.0.0.1:8080
R=$OUT/results.tsv; W=$(mktemp -d); : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $N-app $N-db >/dev/null 2>&1 || true; docker volume rm $N-data >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && { echo "could not pull $1"; exit 1; }; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }
in_image() { docker run --rm --entrypoint bash "$1" -c "$2"; }
start() { docker rm -f $N-app >/dev/null 2>&1 || true
  docker run -d --name $N-app --network $N -p 127.0.0.1:8080:8080 -v $N-data:/data \
    -e icingaweb.passwords.icingaweb2.icingaadmin=Lab-only-4711 \
    -e icingaweb.authentication.icingaweb2.backend=db -e icingaweb.authentication.icingaweb2.resource=icingaweb_db \
    -e icingaweb.config.global.config_backend=db -e icingaweb.config.global.config_resource=icingaweb_db \
    -e icingaweb.config.logging.log=php \
    -e icingaweb.groups.icingaweb2.backend=db -e icingaweb.groups.icingaweb2.resource=icingaweb_db \
    -e icingaweb.resources.icingaweb_db.type=db -e icingaweb.resources.icingaweb_db.db=mysql \
    -e icingaweb.resources.icingaweb_db.host=db -e icingaweb.resources.icingaweb_db.dbname=icingaweb \
    -e icingaweb.resources.icingaweb_db.username=icingaweb -e icingaweb.resources.icingaweb_db.password=lab-only \
    -e icingaweb.resources.icingaweb_db.charset=utf8mb4 \
    -e icingaweb.roles.Administrators.users=icingaadmin -e icingaweb.roles.Administrators.permissions='*' "$1" >/dev/null
  for _ in $(seq 90); do [ "$(curl -sL -c "$W/jar" -b "$W/jar" -o /dev/null -w '%{http_code}' --max-time 10 $U/authentication/login)" = 200 ] && return 0; sleep 1; done
  docker logs --tail 40 $N-app; return 1; }
login() { # a real login through the form. A wrong password must fail (control).
  PASS=$1 URL=$U python3 - <<'P'
import os,re,html,http.cookiejar,urllib.request as r,urllib.parse as u
b=os.environ["URL"]; op=r.build_opener(r.HTTPCookieProcessor(http.cookiejar.CookieJar()))
op.open(b+"/authentication/login?_checkCookie=1",timeout=20).read()
p=op.open(b+"/authentication/login",timeout=20).read().decode()
f={}
for t in re.findall(r"<input[^>]*>",p):
    a=dict(re.findall(r'([\w-]+)="([^"]*)"',t))
    if a.get("name") and a.get("type")!="checkbox": f[a["name"]]=html.unescape(a.get("value",""))
f.update(username="icingaadmin",password=os.environ["PASS"])
try: op.open(b+"/authentication/login",u.urlencode(f).encode(),timeout=20).read()
except r.HTTPError as e: e.read()
try: a=op.open(b+"/account",timeout=20); s=a.status; t=a.read().decode(); where=a.geturl().replace(b,"")
except r.HTTPError as e: s=e.code; t=""; where=""
print("inside" if s==200 and "authentication/login" not in where and 'name="password"' not in t else "refused")
P
}
look() { # label
  docker exec -i -u root $N-app sh -c 'cat >/usr/share/icingaweb2/public/lab-probe.php' <probe.php
  curl -s $U/lab-probe.php >"$W/p"; docker exec -u root $N-app rm /usr/share/icingaweb2/public/lab-probe.php
  for k in version sapi; do row "$1" "web_process_$k" "$(awk -F'\t' -v k=$k '$1==k{print $2}' "$W/p")"; done
  row "$1" php_package "$(docker exec $N-app dpkg-query -W -f '${Version}' libapache2-mod-php8.2)"
  row "$1" runs_as "$(docker exec $N-app id -un)"
  row "$1" login_right_password "$(login Lab-only-4711)"; row "$1" login_wrong_password "$(login wrong)"; }

echo "== 1. What is in each tag"
for t in latest 2 2.14 2.14.1 main; do pull $I:$t
  row "$I:$t" php_package "$(in_image $I:$t "dpkg-query -W -f '\${Version}' libapache2-mod-php8.2 2>/dev/null || php -r 'echo PHP_VERSION;'")"
  row "$I:$t" icingaweb_version "$(in_image $I:$t "icingacli version 2>/dev/null | grep -m1 -iE 'icinga web' | tr -s ' ' || true")"
  row "$I:$t" debian "$(in_image $I:$t '. /etc/os-release; echo $PRETTY_NAME')"; done
for t in latest 2 2.14; do row "$I:$t" same_content_as_2.14.1 "$([ "$(docker image inspect -f '{{.RootFS.Layers}}' $I:$t)" = "$(docker image inspect -f '{{.RootFS.Layers}}' $I:2.14.1)" ] && echo yes || echo no)"; done

echo "== 2. What Debian offers that image today"
docker run --rm -u root --entrypoint bash $I:2.14.1 -c 'apt-get update -qq; apt-cache policy libapache2-mod-php8.2; echo "packages an upgrade would change: $(apt-get -s upgrade | grep -c ^Inst)"; cd /tmp; apt-get download -qq php8.2-common 2>/dev/null; dpkg-deb -x php8.2-common_*.deb x; zcat x/usr/share/doc/php8.2-common/changelog.Debian.gz | head -60' | tee "$OUT/debian.txt"

echo "== 3. Icinga Web 2.14.1 as published"
docker network create $N >/dev/null; pull mysql:8.4
docker run -d --name $N-db --network $N --network-alias db -e MYSQL_DATABASE=icingaweb -e MYSQL_USER=icingaweb -e MYSQL_PASSWORD=lab-only -e MYSQL_ROOT_PASSWORD=lab-root mysql:8.4 >/dev/null
for _ in $(seq 90); do docker exec $N-db mysql -h127.0.0.1 -uicingaweb -plab-only -e 'select 1' icingaweb >/dev/null 2>&1 && break; sleep 1; done
start $I:2.14.1; look "published 2.14.1"
docker exec $N-app sh -c 'echo kept > /data/lab.txt'

echo "== 4. The Dockerfile on top of it"
cat Dockerfile
if docker build --pull --no-cache -t $NEW . >"$W/b" 2>&1; then row patched build ok; else row patched build failed; tail -40 "$W/b"; exit 1; fi
tail -5 "$W/b"
start $NEW; look patched
row patched file_on_volume "$(docker exec $N-app cat /data/lab.txt)"
in_image $I:2.14.1 'php -m | sort' >"$W/m.old"; in_image $NEW 'php -m | sort' >"$W/m.new"; row patched php_extensions_changed "$(diff "$W/m.old" "$W/m.new" | grep -c '^[<>]' || true)"
for i in old:$I:2.14.1 new:$NEW; do in_image ${i#*:} 'cd /usr/share && find icingaweb2 icinga-php -type f -exec sha256sum {} + | sort -k2' >"$W/f.${i%%:*}"; done
row patched app_files "$(wc -l <"$W/f.new")"; row patched app_files_changed "$(diff "$W/f.old" "$W/f.new" | grep -c '^[<>]' || true)"
for i in old:$I:2.14.1 new:$NEW; do docker image inspect -f '{{.Config.User}} {{.Config.Entrypoint}} {{.Config.Cmd}} {{.Config.ExposedPorts}}' ${i#*:} >"$W/c.${i%%:*}"; done; cat "$W/c.new"
row patched start_settings_changed "$(diff -q "$W/c.old" "$W/c.new" >/dev/null && echo no || echo yes)"
in_image $I:2.14.1 "dpkg-query -W" | sort >"$W/d.old"; in_image $NEW "dpkg-query -W" | sort >"$W/d.new"; diff "$W/d.old" "$W/d.new" >"$OUT/packages.diff" || true; row patched packages_changed "$(grep -c '^>' "$OUT/packages.diff" || true)"

echo "== 5. Control: the same build without --no-cache keeps the old layer, so the date matters"
docker build -t $NEW-again . 2>&1 | grep -iE 'cached' | tee "$W/cache" || true; row "build again without no-cache" apt_layer "$(grep -q . "$W/cache" && echo "from the cache" || echo rebuilt)"
echo "-- container log, last lines"; docker logs --tail 10 $N-app
rm -rf "$W" 2>/dev/null || true; date -u +"end %FT%TZ"; sha256sum "$R"
