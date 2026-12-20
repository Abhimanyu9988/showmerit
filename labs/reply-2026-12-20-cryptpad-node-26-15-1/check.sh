#!/usr/bin/env bash
# CryptPad 2026.10.2's image has an old Node.js 26 (CVE-2026-143945, fixed in 26.15.1). Its Dockerfile says
# node:lts-slim. Does a plain rebuild of the same CryptPad version pick up the fixed Node.js, and does it run on the
# old data? Reads versions and uses the app normally, no exploit code. Needs Docker, curl, jq, Node.js, Chrome.
# No cloud account. Question: github.com/cryptpad/cryptpad/issues/2491
set -euo pipefail
cd "$(dirname "$0")"; L=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && exit 1; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }
say() { docker run --rm --entrypoint node "$1" -p "$2"; }
OLD=cryptpad/cryptpad:version-2026.10.2; NEW=cryptpad:2026.10.2-rebuilt

echo "== 1. The published tags today"
for i in $OLD cryptpad/cryptpad:latest; do pull $i; row "$i" node "$(say $i process.version)"; row "$i" cryptpad "$(say $i 'require("/cryptpad/package.json").version')"; done
curl -fsS "https://hub.docker.com/v2/repositories/cryptpad/cryptpad/tags?page_size=6" | jq -r '.results[]|[.name,.tag_last_pushed]|@tsv' | tee "$OUT/tags.txt" || true

echo "== 2. An old node:lts-slim is already on the machine: build without and with --pull"
pull node:26.14.0-slim; docker tag node:26.14.0-slim node:lts-slim
SRC='https://github.com/cryptpad/cryptpad.git#2026.10.2'
docker build -q -t cryptpad:no-pull "$SRC" >/dev/null 2>"$OUT/t" || { tail -5 "$OUT/t"; }
row "docker build" node "$(say cryptpad:no-pull process.version)"
docker build -q --pull -t $NEW "$SRC" >/dev/null
row "docker build --pull" node "$(say $NEW process.version)"
row "docker build --pull" cryptpad "$(say $NEW 'require("/cryptpad/package.json").version')"

echo "== 3. A running install: published image, then the rebuilt one on the same data"
W=$(mktemp -d); cd "$W"; npm init -y >/dev/null; PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm i --silent playwright@1.50.1 >/dev/null 2>&1
export SHOT=$OUT/fail.png
trap 'docker rm -fv cpad >/dev/null 2>&1 || true' EXIT
V=(); for d in blob block customize data datastore config; do V+=(-v "cpad-$d:/cryptpad/$d"); done
docker run --rm -u 0 --entrypoint chown "${V[@]}" $OLD 4001:4001 /cryptpad/config   # CryptPad runs as user 4001 and writes its first config here
up() { docker rm -f cpad >/dev/null 2>&1 || true
  docker run -d --name cpad --network host "${V[@]}" "$1" >/dev/null
  for _ in $(seq 60); do curl -fs -o /dev/null --max-time 5 http://localhost:3000/ && break; sleep 3; done
  row "$2" home_page "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 http://localhost:3000/ || true)"
  row "$2" node "$(docker exec cpad node -v)"; }
up $OLD "published, running"
URL=$(node "$L/pad.mjs" new) || { docker logs --tail 30 cpad; exit 1; }
row "published, running" pad_text "$(node "$L/pad.mjs" open "$URL")"
up $NEW "rebuilt, same data"
row "rebuilt, same data" pad_text "$(node "$L/pad.mjs" open "$URL" || echo failed)"
row "rebuilt, same data" new_pad "$(node "$L/pad.mjs" new >/dev/null && echo ok || echo failed)"
sleep 70; row "rebuilt, same data" docker_health "$(docker inspect -f '{{.State.Health.Status}}' cpad)"
row "rebuilt, same data" restarts "$(docker inspect -f '{{.RestartCount}}' cpad)"
docker logs cpad >"$OUT/rebuilt.log" 2>&1 || true
up $OLD "back to published"; row "back to published" pad_text "$(node "$L/pad.mjs" open "$URL" || echo failed)"
rm -f "$OUT/t"; date -u +"end %FT%TZ"; sha256sum "$R"
