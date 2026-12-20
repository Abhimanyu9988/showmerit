#!/usr/bin/env bash
# Outline 1.13.0's image runs Node.js 26.13.1 (CVE-2026-143945, fixed in 26.15.1). Can a self-hoster keep 1.13.0 and
# only change Node.js, with a two-line Dockerfile? Reads versions and uses the app normally, no exploit code.
# Needs Docker, curl, jq. No cloud account. Question: github.com/outline/outline/issues/15121
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'; docker compose version
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && exit 1; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }
W=$(mktemp -d); cd "$W"; export COMPOSE_PROJECT_NAME=outline-lab IMG=outlinewiki/outline:1.13.0
trap 'docker compose down -v >/dev/null 2>&1 || true' EXIT

echo "== 1. What the published tags have today"
for i in outlinewiki/outline:1.13.0 outlinewiki/outline:latest node:26.15.1-slim; do pull $i
  row "$i" node "$(docker run --rm --entrypoint node $i -p process.version)"
  row "$i" debian "$(docker run --rm --entrypoint cat $i /etc/debian_version)"; done
row "1.13.0 and latest" same_image "$([ "$(docker image inspect -f '{{.Id}}' outlinewiki/outline:1.13.0)" = "$(docker image inspect -f '{{.Id}}' outlinewiki/outline:latest)" ] && echo yes || echo no)"
curl -fsS "https://hub.docker.com/v2/repositories/outlinewiki/outline/tags?page_size=12" | jq -r '.results[]|[.name,.tag_last_pushed]|@tsv' | tee "$OUT/tags.txt" || true

echo "== 2. The two lines"
printf 'FROM outlinewiki/outline:1.13.0\nCOPY --from=node:26.15.1-slim /usr/local/bin/node /usr/local/bin/node\n' >Dockerfile
cat Dockerfile; docker build -q --pull -t outline:1.13.0-node26.15.1 . >/dev/null
P=outline:1.13.0-node26.15.1
row patched node "$(docker run --rm --entrypoint node $P -p process.version)"
row patched node_files "$(docker run --rm -u 0 --entrypoint sh $P -c 'find / -xdev -type f -name node -perm -u+x 2>/dev/null | sort | tr "\n" " "')"
for i in outlinewiki/outline:1.13.0 $P; do
  row "$i" outline_version "$(docker run --rm --entrypoint node $i -p 'require("/opt/outline/package.json").version')"
  row "$i" user "$(docker image inspect -f '{{.Config.User}}' $i)"
  row "$i" modules_abi "$(docker run --rm --entrypoint node $i -p process.versions.modules)"
  docker run --rm -i --entrypoint sh $i -c 'cd /opt/outline; find node_modules -name "*.node" -type f | sort | while read -r f; do node -e "try{process.dlopen({exports:{}},require(\"path\").resolve(process.argv[1]));console.log(\"ok\",process.argv[1])}catch(e){console.log(\"FAIL\",process.argv[1],e.message.split(\"\\n\")[0].slice(0,120))}" "$f"; done' >"$OUT/native-$([ $i = $P ] && echo patched || echo published).txt" || true
done
row native_modules same_result "$(cmp -s "$OUT/native-published.txt" "$OUT/native-patched.txt" && echo yes || echo no)"
row native_modules loaded "$(grep -c ^ok "$OUT/native-patched.txt" || true) of $(wc -l <"$OUT/native-patched.txt")"

echo "== 3. A running install: published image first, then the patched one over the same data"
cat >docker-compose.yml <<'Y'
services:
  outline:
    image: ${IMG}
    ports: ["127.0.0.1:3000:3000"]
    environment:
      NODE_ENV: production
      URL: http://localhost:3000
      PORT: "3000"
      SECRET_KEY: ${S1}
      UTILS_SECRET: ${S2}
      DATABASE_URL: postgres://user:pass@postgres:5432/outline
      PGSSLMODE: disable
      REDIS_URL: redis://redis:6379
      FILE_STORAGE: local
      FORCE_HTTPS: "false"
      ENABLE_UPDATES: "false"
    volumes: ["storage:/var/lib/outline/data"]
    depends_on: { postgres: { condition: service_healthy }, redis: { condition: service_started } }
  redis: { image: "redis:8" }
  postgres:
    image: postgres:17
    environment: { POSTGRES_USER: user, POSTGRES_PASSWORD: pass, POSTGRES_DB: outline }
    healthcheck: { test: ["CMD", "pg_isready", "-U", "user", "-d", "outline"], interval: 3s, retries: 30 }
    volumes: ["db:/var/lib/postgresql/data"]
volumes: { storage: {}, db: {} }
Y
export S1=$(openssl rand -hex 32) S2=$(openssl rand -hex 32)
B=http://localhost:3000
api() { curl -sS --max-time 60 -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d "$2" "$B/api/$1"; }
up() { IMG=$1 docker compose --progress quiet up -d ${BUILD:-} >/dev/null
  for _ in $(seq 100); do [ "$(curl -s --max-time 5 $B/_health || true)" = OK ] && break; sleep 3; done
  row "$2" health "$(curl -s --max-time 5 $B/_health || echo none)"
  row "$2" node_of_running_server "$(docker compose exec -T outline node -e 'const fs=require("fs");for(const p of fs.readdirSync("/proc").filter(x=>/^\d+$/.test(x))){try{const c=fs.readFileSync("/proc/"+p+"/cmdline","utf8");if(c.includes("build/server/index.js")){console.log(require("child_process").execFileSync("/proc/"+p+"/exe",["-p","process.version"]).toString().trim());break}}catch(e){}}')"
  row "$2" start_page "$(curl -s -o /dev/null -w '%{http_code}' -L $B/)"; }
look() { row "$1" who_am_i "$(api auth.info '{}' | jq -r '.data.user.name // .error')"
  row "$1" document "$(api documents.info "{\"id\":\"$DOC\"}" | jq -r '.data.title // .error')"
  row "$1" search "$(for _ in 1 2 3 4 5; do n=$(api documents.search '{"query":"walrus"}' | jq -r '.data|length'); [ "$n" -gt 0 ] && break; sleep 2; done; echo "$n hit")"; }
up outlinewiki/outline:1.13.0 "published, running"
curl -sS -o /dev/null -c jar -H 'Content-Type: application/json' -d '{"teamName":"Lab","userName":"Lab Admin","userEmail":"lab@example.com"}' $B/api/installation.create
TOKEN=$(awk '$6=="accessToken"{print $7}' jar); [ -n "$TOKEN" ] || { echo "no session"; cat jar | cut -c1-60; docker compose logs --tail 40 outline; exit 1; }
COL=$(api collections.create '{"name":"Lab"}' | jq -r .data.id)
DOC=$(api documents.create "{\"title\":\"Before the swap\",\"text\":\"a walrus\",\"collectionId\":\"$COL\",\"publish\":true}" | jq -r .data.id)
look "published, running"
echo "-- the way a reader would do it: Dockerfile next to the compose file, build: . instead of image:"
row "$P" NODE_VERSION_env "$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' $P | grep ^NODE_VERSION)"
cp docker-compose.yml image.yml; sed -i 's|^    image: ${IMG}|    build: .|' docker-compose.yml; grep -n 'build: .' docker-compose.yml
BUILD=--build up $P "patched, same data"
look "patched, same data"
row "patched, same data" node_v_in_container "$(docker compose exec -T outline node -v)"
row "patched, same data" old_document_count "$(api documents.list '{}' | jq -r '.data|length')"
D2=$(api documents.create "{\"title\":\"After the swap\",\"text\":\"second\",\"collectionId\":\"$COL\",\"publish\":true}" | jq -r '.data.title // .error'); row "patched, same data" new_document "$D2"
sleep 75; row "patched, same data" docker_health "$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q outline)")"
row "patched, same data" restarts "$(docker inspect -f '{{.RestartCount}}' "$(docker compose ps -q outline)")"
docker compose logs --no-color outline >o.log 2>&1 || true
row "patched, same data" error_lines_in_log "$(grep -ciE '"level":"error"|unhandled|ERR_DLOPEN' o.log || true)"; grep -iE '"level":"error"|unhandled|ERR_DLOPEN' o.log | head -5 | cut -c1-300 || true
cp image.yml docker-compose.yml; up outlinewiki/outline:1.13.0 "back to published"; look "back to published"
date -u +"end %FT%TZ"; sha256sum "$R"
