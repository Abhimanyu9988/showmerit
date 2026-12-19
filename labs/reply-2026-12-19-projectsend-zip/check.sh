#!/usr/bin/env bash
# ProjectSend's Docker image and the PHP fixes of 17 December 2026: which PHP is in it, and can a user rebuild it with the
# fixed PHP and keep his data? Versions and settings only, no exploit code. Needs Docker, git and curl. No cloud account.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
V=${V:-2.10.0}; FIXED=8.4.29; I=projectsend/projectsend; NEW=projectsend-rebuilt:$V; N=pslab; U=http://127.0.0.1:8080
R=$OUT/results.tsv; W=$(mktemp -d); : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
clean() { docker rm -fv $N-app $N-db $N-redis $N-src >/dev/null 2>&1 || true; docker volume rm $N-storage >/dev/null 2>&1 || true; docker network rm $N >/dev/null 2>&1 || true; }
trap clean EXIT; clean
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && { echo "could not pull $1"; exit 1; }; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }
# The environment of the project's own compose.example.yaml, plus a first administrator.
start() { docker rm -f $N-app >/dev/null 2>&1 || true
  docker run -d --name $N-app --network $N -p 127.0.0.1:8080:80 -v $N-storage:/var/www/html/storage \
    -e APP_URL=$U -e APP_ENV=production -e APP_DEBUG=false -e DB_CONNECTION=mysql -e DB_HOST=db -e DB_PORT=3306 \
    -e DB_DATABASE=projectsend -e DB_USERNAME=projectsend -e DB_PASSWORD=lab-only -e REDIS_HOST=redis -e CACHE_STORE=redis \
    -e SESSION_DRIVER=redis -e QUEUE_CONNECTION=redis -e ADMIN_EMAIL=lab@example.com -e ADMIN_PASSWORD=Lab-only-Pass-4711 "$1" >/dev/null
  for _ in $(seq 120); do [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 $U/up)" = 200 ] && return 0; sleep 1; done
  docker logs --tail 40 $N-app; return 1; }
login() { # a real login through the form, then the first page behind it. A wrong password must fail (control).
  PASS=$1 URL=$U python3 - <<'P'
import os,re,urllib.request as r,urllib.parse as u
base=os.environ["URL"]; jar={}
class No(r.HTTPRedirectHandler):
    def redirect_request(*a): return None
op=r.build_opener(No)
def go(path,data=None,**h):
    # cookies by hand, because curl doesn't send "Secure" cookies over plain http
    h["Cookie"]="; ".join(f"{k}={v}" for k,v in jar.items())
    try: a=op.open(r.Request(base+path,data,h),timeout=20)
    except r.HTTPError as e: a=e
    for c in a.headers.get_all("Set-Cookie") or []:
        k,v=c.split(";")[0].split("=",1); jar[k]=v
    return a.status if hasattr(a,"status") else a.code, (a.headers.get("Location") or "").replace(base,"")
go("/login"); import sys
print("-- cookies:",sorted(jar),file=sys.stderr)
t=u.unquote(next((v for k,v in jar.items() if "XSRF" in k.upper()),""))
p=go("/login",u.urlencode({"email":"lab@example.com","password":os.environ["PASS"]}).encode(),**{"X-XSRF-TOKEN":t,"Accept":"text/html","Referer":base+"/login"})
d=go("/dashboard"); print("login",p[0],p[1],"then dashboard",d[0],d[1])
P
}
look() { # label
  row "$1" php_in_the_web_process "$(docker exec -i $N-app sh -c 'cat >public/lab-probe.php' <probe.php; curl -s $U/lab-probe.php >"$W/p"; docker exec $N-app rm public/lab-probe.php; awk -F'\t' '$1=="version"{print $2}' "$W/p")"
  for k in sapi jit lc_ctype virtual_function; do row "$1" $k "$(awk -F'\t' -v k=$k '$1==k{print $2}' "$W/p")"; done
  row "$1" alpine "$(docker exec $N-app cat /etc/alpine-release)"
  row "$1" mysql_connection_charset "$(docker exec -u www-data $N-app php -r 'require "vendor/autoload.php"; $a=require "bootstrap/app.php"; $a->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap(); echo Illuminate\Support\Facades\DB::selectOne("select @@character_set_client c")->c;' 2>&1 | tail -1)"
  row "$1" projectsend "$(docker exec $N-app sh -c "grep -oE \"'version' => '[^']*\" config/projectsend.php | cut -d\\' -f4")"
  row "$1" login_right_password "$(login Lab-only-Pass-4711)"; row "$1" login_wrong_password "$(login wrong)"
  docker exec $N-app php -m | sort >"$W/m.$2"; }

echo "== 1. The published image"
pull $I:$V; pull $I:latest; pull mysql:8.4; pull redis:7-alpine
[ "$(docker image inspect -f '{{.Id}}' $I:$V)" = "$(docker image inspect -f '{{.Id}}' $I:latest)" ] && row "$I:latest" same_as "$V"
docker network create $N >/dev/null
docker run -d --name $N-redis --network $N --network-alias redis redis:7-alpine >/dev/null
docker run -d --name $N-db --network $N --network-alias db -e MYSQL_DATABASE=projectsend -e MYSQL_USER=projectsend -e MYSQL_PASSWORD=lab-only -e MYSQL_ROOT_PASSWORD=lab-root mysql:8.4 >/dev/null
for _ in $(seq 90); do docker exec $N-db mysql -h127.0.0.1 -uprojectsend -plab-only -e 'select 1' projectsend >/dev/null 2>&1 && break; sleep 1; done
start $I:$V; look "published $V" old
docker exec -u www-data $N-app sh -c 'echo kept > storage/app/files/lab.txt'
KEY=$(docker exec $N-app grep '^APP_KEY=' storage/.env | sha256sum)

echo "== 2. Rebuild it the way the Dockerfile describes: release zip unpacked as app/, the docker files beside it"
mkdir "$W/build"; cd "$W/build"
curl -fsSLO --retry 3 https://github.com/projectsend/projectsend/releases/download/v$V/projectsend-$V.zip
curl -fsSL --retry 3 https://github.com/projectsend/projectsend/releases/download/v$V/projectsend-$V.zip.sha256 | sha256sum -c - && row "release zip" checksum ok
unzip -Z1 projectsend-$V.zip | cut -d/ -f1 | sort | uniq -c | sort -rn > "$W/top"; head -40 "$W/top"; grep -c . "$W/top"
unzip -q projectsend-$V.zip -d app
if [ "$(ls -A app | wc -l)" = 1 ]; then row "release zip" top_folder "$(ls -A app)"; mv app wrap; mv wrap/* app; fi
git clone -q --depth 1 -b v$V https://github.com/projectsend/projectsend src
(cd src && git log -1 --format='source %H %cd %D'); grep -nE '^FROM|^ARG' src/docker/production/Dockerfile
mv src/docker .; ls -A; ls -A app > "$W/app"; head -40 "$W/app"
echo "-- control: the Dockerfile's own version guard refuses a PHP that is too old"
if docker build -q -f docker/production/Dockerfile --build-arg PHP_MIN_VERSION=8.4.99 . >"$W/g" 2>&1; then row "guard at 8.4.99" build "went through"; else row "guard at 8.4.99" build refused; grep -m1 'PHP [0-9.]* is below' "$W/g" || true; fi
if docker build --pull --no-cache -f docker/production/Dockerfile --build-arg PHP_MIN_VERSION=$FIXED -t $NEW . >"$W/b" 2>&1; then row rebuilt build ok; else row rebuilt build failed; tail -40 "$W/b"; exit 1; fi
cd "$OLDPWD"

echo "== 3. The rebuilt image on the same database and the same volume"
start $NEW; look rebuilt new
row rebuilt file_still_there "$(docker exec $N-app cat storage/app/files/lab.txt)"
row rebuilt same_app_key "$([ "$KEY" = "$(docker exec $N-app grep '^APP_KEY=' storage/.env | sha256sum)" ] && echo yes || echo no)"
row rebuilt php_extensions_changed "$(diff "$W/m.old" "$W/m.new" | grep -c '^[<>]' || true)"
row rebuilt app_files_changed "$(for i in $I:$V $NEW; do docker run --rm --entrypoint sh $i -c 'cd /var/www/html && find . -path ./storage -prune -o -type f -exec sha256sum {} + | sort -k2' >"$W/f.${i%%[:/]*}"; done; diff "$W/f.projectsend" "$W/f.projectsend-rebuilt" | grep -c '^[<>]' || true)"
for _ in $(seq 60); do h=$(docker inspect -f '{{.State.Health.Status}}' $N-app); [ "$h" = healthy ] && break; sleep 2; done; row rebuilt docker_health "$h"
echo "-- container log, last lines"; docker logs --tail 15 $N-app
rm -rf "$W" 2>/dev/null || true; date -u +"end %FT%TZ"; sha256sum "$R"
